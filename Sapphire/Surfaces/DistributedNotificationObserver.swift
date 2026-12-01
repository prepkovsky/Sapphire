import Foundation

/// Calls `handler` for system-wide notifications such as `com.apple.screenIsLocked`.
///
/// Distributed notifications can be held back while an app isn't active, and a menu bar app almost never is.
/// Asking for immediate delivery avoids that, and only the selector-based API can ask for it.
final class DistributedNotificationObserver: NSObject {
    private let handler: (Notification.Name) -> Void

    init(names: [String], handler: @escaping (Notification.Name) -> Void) {
        self.handler = handler
        super.init()
        for name in names {
            DistributedNotificationCenter.default().addObserver(
                self,
                selector: #selector(received(_:)),
                name: Notification.Name(name),
                object: nil,
                suspensionBehavior: .deliverImmediately
            )
        }
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func received(_ notification: Notification) {
        handler(notification.name)
    }
}
