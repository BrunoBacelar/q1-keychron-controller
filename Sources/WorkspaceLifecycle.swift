import AppKit

@MainActor final class WorkspaceLifecycle {
    private let center: NotificationCenter
    private var observations: [NSObjectProtocol] = []
    init(center: NotificationCenter = NSWorkspace.shared.notificationCenter,
         onSleep: @escaping @MainActor () -> Void, onWake: @escaping @MainActor () -> Void) {
        self.center = center
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observations.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in onSleep() } })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observations.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in onWake() } })
        }
    }
    deinit { for observation in observations { center.removeObserver(observation) } }
}
