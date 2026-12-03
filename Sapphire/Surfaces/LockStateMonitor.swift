import AppKit
import Observation

/// Whether the screen is locked, and whether anything on it can be seen at all, kept up to date from the
/// notifications loginwindow, the screen saver and NSWorkspace post.
@Observable
final class LockStateMonitor {
    private(set) var isLocked: Bool
    /// `false` while the display sleeps, the screen saver runs or another user has the Mac (fast user switching):
    /// nothing Sapphire draws could be seen then, so nothing needs to run.
    var isScreenVisible: Bool { !isDisplayAsleep && !isScreenSaverRunning && isSessionActive }

    @ObservationIgnored private var isDisplayAsleep: Bool
    @ObservationIgnored private var isScreenSaverRunning = false
    @ObservationIgnored private var isSessionActive: Bool
    @ObservationIgnored private var handlers: [() -> Void] = []
    @ObservationIgnored private var lockHandlers: [(Bool) -> Void] = []
    @ObservationIgnored private var lockObserver: DistributedNotificationObserver?
    @ObservationIgnored private var screenSaverObserver: DistributedNotificationObserver?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        let session = Self.session()
        isLocked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false
        isSessionActive = session?["kCGSSessionOnConsoleKey"] as? Bool ?? true
        isDisplayAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        lockObserver = DistributedNotificationObserver(names: ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"]) { [weak self] name in
            self?.setLocked(name.rawValue == "com.apple.screenIsLocked")
        }
        // A plain lock doesn't start the screen saver, but one that runs is drawn where the lock screen is.
        screenSaverObserver = DistributedNotificationObserver(names: ["com.apple.screensaver.didstart", "com.apple.screensaver.didstop"]) { [weak self] name in
            self?.update { $0.isScreenSaverRunning = name.rawValue == "com.apple.screensaver.didstart" }
        }
        observe(NSWorkspace.screensDidSleepNotification) { $0.isDisplayAsleep = true }
        observe(NSWorkspace.screensDidWakeNotification) { $0.isDisplayAsleep = false }
        observe(NSWorkspace.sessionDidResignActiveNotification) { $0.isSessionActive = false }
        observe(NSWorkspace.sessionDidBecomeActiveNotification) { monitor in
            monitor.isSessionActive = true
            // Locking and unlocking may have happened while another user had the Mac.
            monitor.isLocked = Self.session()?["CGSSessionScreenIsLocked"] as? Bool ?? monitor.isLocked
        }
    }

    /// Called whenever the lock or what can be seen changes, in the order the handlers were added.
    func addHandler(_ handler: @escaping () -> Void) {
        handlers.append(handler)
    }

    /// Called only on locking and unlocking, with whether the screen is now locked.
    func addLockHandler(_ handler: @escaping (Bool) -> Void) {
        lockHandlers.append(handler)
    }

    private func setLocked(_ locked: Bool) {
        update { $0.isLocked = locked }
    }

    /// Applies a change, and tells the handlers if it changed anything.
    private func update(_ change: @MainActor (LockStateMonitor) -> Void) {
        let wasLocked = isLocked, wasVisible = isScreenVisible
        change(self)
        if isLocked != wasLocked {
            for handler in lockHandlers { handler(isLocked) }
        }
        if isLocked != wasLocked || isScreenVisible != wasVisible {
            for handler in handlers { handler() }
        }
    }

    private func observe(_ name: Notification.Name, _ change: @escaping @MainActor (LockStateMonitor) -> Void) {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update(change) }
        })
    }

    private static func session() -> [String: Any]? {
        CGSessionCopyCurrentDictionary() as? [String: Any]
    }
}
