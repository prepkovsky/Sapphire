import AppKit
import Observation

/// Whether the screen is locked, kept up to date from the notifications loginwindow posts.
@Observable
final class LockStateMonitor {
    private(set) var isLocked: Bool
    @ObservationIgnored var onChange: ((Bool) -> Void)?
    @ObservationIgnored private var observer: DistributedNotificationObserver?

    init() {
        isLocked = Self.sessionIsLocked()
        observer = DistributedNotificationObserver(names: ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"]) { [weak self] name in
            self?.setLocked(name.rawValue == "com.apple.screenIsLocked")
        }
    }

    private func setLocked(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        onChange?(locked)
    }

    /// The state at launch, before any notification has arrived.
    private static func sessionIsLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}
