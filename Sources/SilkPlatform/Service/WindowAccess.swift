import ApplicationServices

/// Whether an app's `kAXWindows` can be believed. A login session can get stuck in the state apps
/// are in behind the lock screen (seen after a WindowServer crash): every app, also one launched
/// later, answers with its application element in place of each window, although the session
/// isn't locked. Nothing in the session dictionary shows it; only the answers do.
enum WindowAccess: Equatable, Sendable {
    /// The app listed no windows, which says nothing either way.
    case unknown
    /// The app listed at least one real window.
    case available
    /// The app listed only stand-ins: its own application element.
    case withheld

    /// `realWindows` is how many of `elements` resolved to a window id. An app that mixes real
    /// windows with odd elements still counts as available.
    init(listed elements: [AXUIElement], realWindows: Int, app: AXUIElement) {
        if realWindows > 0 {
            self = .available
        } else if elements.contains(where: { CFEqual($0, app) }) {
            self = .withheld
        } else {
            self = .unknown
        }
    }
}

/// The apps' ``WindowAccess`` combined. A single app answering with stand-ins is that app's bug;
/// macOS withholds windows when some app does and none lists a real one.
struct WindowAccessSummary {
    private var states: [pid_t: WindowAccess] = [:]

    var hasWithheld: Bool { states.values.contains(.withheld) }
    var isBlocked: Bool { hasWithheld && !states.values.contains(.available) }

    mutating func update(_ pid: pid_t, _ access: WindowAccess) { states[pid] = access }
    mutating func remove(_ pid: pid_t) { states[pid] = nil }
}
