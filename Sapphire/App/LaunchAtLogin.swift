import AppKit
import OSLog
import ServiceManagement

/// Opens Sapphire when the user logs in, as one of the system's login items. Off until the user turns it on.
@Observable
final class LaunchAtLogin {
    private(set) var status = SMAppService.mainApp.status
    private(set) var problem: String?

    private var observers: [NSObjectProtocol] = []
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "LaunchAtLogin")

    init() {
        // The user can also change it in System Settings, which tells no one, so it's read again whenever
        // our menu opens or Sapphire comes to the front.
        for name in [NSMenu.didBeginTrackingNotification, NSApplication.didBecomeActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    /// Also on while macOS waits for the user to allow it, since that's the user's choice; see `needsApproval`.
    var isEnabled: Bool {
        get { status == .enabled || status == .requiresApproval }
        set { setEnabled(newValue) }
    }

    /// Turned on, but macOS won't open Sapphire at login until the user allows it in Login Items.
    var needsApproval: Bool { status == .requiresApproval }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func refresh() {
        let current = SMAppService.mainApp.status
        if current != status { status = current }
    }

    private func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            problem = nil
            log.notice("Open at login \(enabled ? "on" : "off", privacy: .public)")
        } catch {
            problem = "Couldn't turn opening at login \(enabled ? "on" : "off"): \(error.localizedDescription)"
            log.error("Couldn't turn opening at login \(enabled ? "on" : "off", privacy: .public): \(error, privacy: .public)")
        }
        refresh()
    }
}
