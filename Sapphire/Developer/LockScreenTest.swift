#if DEBUG
import AppKit
import OSLog
import SkyLightBridge

/// Spike L from the plan: can Sapphire draw on the lock screen, and can it take clicks there?
/// Debug builds only. Everything it sees goes to the unified log; read it back with:
///
///     log show --last 1h --style compact --predicate 'subsystem == "dev.patrikrepkovsky.sapphire"'
@Observable
final class LockScreenTest {
    var isEnabled = UserDefaults.standard.bool(forKey: LockScreenTest.enabledKey) {
        didSet { enabledChanged() }
    }
    private(set) var status = "Off"
    private(set) var tapCount = 0
    private(set) var panels: [LockScreenTestPanel] = []

    var isLocked: Bool { lockState.isLocked }

    @ObservationIgnored private let lockState: LockStateMonitor
    @ObservationIgnored private var space: LockScreenSpace?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var screenSaverObserver: DistributedNotificationObserver?

    private static let enabledKey = "LockScreenTest.enabled"
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "LockScreenTest")

    init(lockState: LockStateMonitor) {
        self.lockState = lockState
        log.notice("Launched. Screen locked: \(lockState.isLocked, privacy: .public)")
        lockState.addLockHandler { [weak self] locked in self?.lockStateChanged(locked) }
        observeSystemEvents()
        if isEnabled { prepareSpace() }
    }

    func togglePanelsNow() {
        if panels.isEmpty { showPanels(reason: "menu") } else { hidePanels() }
    }

    func tap(on screenName: String) {
        tapCount += 1
        log.notice("Tap \(self.tapCount, privacy: .public) on \(screenName, privacy: .public). Screen locked: \(self.isLocked, privacy: .public)")
    }

    func crashSoon() {
        status = "Crashing in 20 seconds…"
        log.notice("Crash armed for 20 seconds from now")
        Task {
            try? await Task.sleep(for: .seconds(20))
            fatalError("Intentional crash from the lock screen test")
        }
    }

    private func enabledChanged() {
        UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
        log.notice("Test \(self.isEnabled ? "enabled" : "disabled", privacy: .public)")
        if isEnabled {
            prepareSpace()
        } else {
            hidePanels()
            status = "Off"
        }
    }

    private func lockStateChanged(_ locked: Bool) {
        log.notice("Screen \(locked ? "locked" : "unlocked", privacy: .public)")
        guard isEnabled else { return }
        if locked { showPanels(reason: "lock") } else { hidePanels() }
    }

    @discardableResult
    private func prepareSpace() -> LockScreenSpace? {
        if let space { return space }
        do {
            let space = try LockScreenSpace()
            self.space = space
            status = "SkyLight ready (space \(space.spaceID))"
            log.notice("Space \(space.spaceID, privacy: .public) on connection \(space.connectionID, privacy: .public). Set level → \(space.setLevelResult, privacy: .public), show → \(space.showResult, privacy: .public)")
            return space
        } catch {
            status = "SkyLight unavailable: \(error)"
            log.error("SkyLight unavailable: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private func showPanels(reason: String) {
        hidePanels()
        guard let space = prepareSpace() else { return }
        for screen in NSScreen.screens {
            let name = screen.localizedName
            let panel = LockScreenTestPanel(screen: screen, content: LockScreenTestView(test: self, screenName: name))
            let result = space.add(windowNumber: panel.windowNumber)
            panel.orderFrontRegardless()
            panels.append(panel)
            log.notice("Panel \(panel.windowNumber, privacy: .public) on \(name, privacy: .public) (\(reason, privacy: .public)). Add to space → \(result, privacy: .public)")
        }
    }

    private func hidePanels() {
        guard !panels.isEmpty else { return }
        panels.forEach { $0.close() }
        panels.removeAll()
        log.notice("Panels removed")
    }

    private func screensChanged() {
        log.notice("Screens changed: \(NSScreen.screens.map(\.localizedName).joined(separator: ", "), privacy: .public)")
        if !panels.isEmpty { showPanels(reason: "screens changed") }
    }

    private func observeSystemEvents() {
        let workspaceEvents: [Notification.Name] = [
            NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
        ]
        for name in workspaceEvents {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.log.notice("System: \(name.rawValue, privacy: .public)") }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        })
        screenSaverObserver = DistributedNotificationObserver(names: ["com.apple.screensaver.didstart", "com.apple.screensaver.didstop"]) { [weak self] name in
            self?.log.notice("System: \(name.rawValue, privacy: .public)")
        }
    }
}
#endif
