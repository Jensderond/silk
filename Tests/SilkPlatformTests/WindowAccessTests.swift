import AppKit
import ApplicationServices
import Foundation
import Testing
@testable import SilkPlatform

struct WindowAccessTests {
    private let app = AXUIElementCreateApplication(getpid())
    private let other = AXUIElementCreateSystemWide()

    @Test func onlyTheAppsOwnElementCountsAsWithheld() {
        // Equal, not identical: AX hands out a new element for every answer.
        let standIn = AXUIElementCreateApplication(getpid())
        #expect(WindowAccess(listed: [standIn, standIn], realWindows: 0, app: app) == .withheld)
        #expect(WindowAccess(listed: [], realWindows: 0, app: app) == .unknown)
        #expect(WindowAccess(listed: [other], realWindows: 0, app: app) == .unknown)  // Finder's desktop
        #expect(WindowAccess(listed: [standIn, other], realWindows: 1, app: app) == .available)
    }

    @Test func blockedOnlyWhenNoAppListsARealWindow() {
        var summary = WindowAccessSummary()
        #expect(!summary.isBlocked)
        summary.update(1, .unknown)
        #expect(!summary.isBlocked)
        summary.update(2, .withheld)
        #expect(summary.isBlocked)
        summary.update(3, .available)
        #expect(!summary.isBlocked)
        summary.remove(3)
        #expect(summary.isBlocked)
        summary.update(2, .available)
        #expect(!summary.isBlocked)
    }
}

/// The service's reports, with a `sleep` child as the app: it answers no AX, so its worker reports
/// nothing itself and the tests feed ``PlatformService/windowAccessChanged(_:_:)``.
@MainActor
struct WindowAccessReportTests {
    private final class Harness {
        let app = Process()
        let service: PlatformService
        var reports: [Bool] = []
        var pid: pid_t { app.processIdentifier }

        @MainActor init(grace: TimeInterval) throws {
            app.executableURL = URL(fileURLWithPath: "/bin/sleep")
            app.arguments = ["30"]
            try app.run()
            service = PlatformService(focusBackend: .appKit, windowAccessGrace: grace, isProcessAlive: { _ in true })
            service.screenLock.isLocked = false
            service.onEvent = { [unowned self] in if case .windowAccessBlocked(let blocked) = $0 { reports.append(blocked) } }
            service.startWorker(.current, pid: pid)
        }

        deinit { app.terminate() }

        @MainActor func waitForReports(_ count: Int) async {
            for _ in 0 ..< 200 where reports.count < count { try? await Task.sleep(for: .milliseconds(10)) }
        }
    }

    @Test func reportsALastingBlockOnceAndItsEnd() async throws {
        let harness = try Harness(grace: 0.05)
        harness.service.windowAccessChanged(harness.pid, .withheld)
        #expect(harness.reports.isEmpty)
        await harness.waitForReports(1)
        harness.service.evaluateWindowAccess()
        try await Task.sleep(for: .milliseconds(150))
        #expect(harness.reports == [true])
        harness.service.windowAccessChanged(harness.pid, .available)
        #expect(harness.reports == [true, false])
    }

    @Test func aMomentaryBlockIsNotReported() async throws {
        let harness = try Harness(grace: 0.2)
        harness.service.windowAccessChanged(harness.pid, .withheld)
        harness.service.windowAccessChanged(harness.pid, .available)
        try await Task.sleep(for: .milliseconds(400))
        #expect(harness.reports.isEmpty)
    }

    @Test func behindTheLockScreenNothingIsReported() async throws {
        let harness = try Harness(grace: 0.05)
        harness.service.screenLock.isLocked = true
        harness.service.windowAccessChanged(harness.pid, .withheld)
        try await Task.sleep(for: .milliseconds(200))
        #expect(harness.reports.isEmpty)
        // Still withheld after unlock: that is the stuck state.
        harness.service.screenLock.isLocked = false
        harness.service.evaluateWindowAccess()
        await harness.waitForReports(1)
        #expect(harness.reports == [true])
    }
}
