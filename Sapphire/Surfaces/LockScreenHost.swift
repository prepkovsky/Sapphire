import AppKit
import NowPlayingKit
import OSLog
import SapphireCore
import SapphireWidgets
import SkyLightBridge
import SwiftUI

/// Shows the lock screen layout while the Mac is locked: one window per widget, on every display.
///
/// The windows go into a SkyLight space drawn above the lock screen (see `LockScreenSpace`). They never become key,
/// so the password field keeps the keyboard, and they stay clear of the clock and the login (`LockScreenSafeZones`).
/// Nothing is drawn while the Mac is unlocked or the display is asleep.
@Observable
final class LockScreenHost {
    var isEnabled = UserDefaults.standard.object(forKey: LockScreenHost.enabledKey) as? Bool ?? true {
        didSet { enabledChanged() }
    }
    /// Set when the widgets can't be shown, for the menu.
    private(set) var problem: String?

    @ObservationIgnored private let lockState: LockStateMonitor
    @ObservationIgnored private let layouts: LayoutModel
    @ObservationIgnored private let nowPlaying: NowPlayingState
    @ObservationIgnored private let battery: BatteryState
    @ObservationIgnored private var space: LockScreenSpace?
    @ObservationIgnored private var panels: [WidgetPanel] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var isDisplayAsleep = false

    private static let enabledKey = "LockScreenWidgets.enabled"
    /// Where SkyLightWindow puts its windows, known to show above the lock screen.
    private static let windowLevel = NSWindow.Level(rawValue: Int(Int32.max - 2))
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "LockScreenHost")

    init(lockState: LockStateMonitor, layouts: LayoutModel, nowPlaying: NowPlayingState, battery: BatteryState) {
        self.lockState = lockState
        self.layouts = layouts
        self.nowPlaying = nowPlaying
        self.battery = battery
        lockState.addHandler { [weak self] _ in self?.refresh() }
        layouts.addHandler { [weak self] surface in
            if surface == .lockScreen { self?.layoutChanged() }
        }
        observeSystemEvents()
        // Ready before the first lock, so the widgets appear without delay.
        if isEnabled { prepareSpace() }
        refresh()
    }

    /// Rebuilds the windows from the current layout, if they're showing.
    func layoutChanged() {
        if !panels.isEmpty { show(reason: "layout changed") }
    }

    private func refresh() {
        if isEnabled, lockState.isLocked, !isDisplayAsleep {
            show(reason: "locked")
        } else {
            hide()
        }
    }

    private func enabledChanged() {
        UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
        log.notice("Lock screen widgets \(self.isEnabled ? "on" : "off", privacy: .public)")
        refresh()
    }

    private func show(reason: String) {
        hide()
        guard let space = prepareSpace() else { return }
        let layout = layouts.document.lockScreen
        for screen in NSScreen.screens {
            let size = screen.frame.size
            let (geometry, blocked) = GridGeometry.forSurface(layout, in: size, safeZones: LockScreenSafeZones.rects(in: size))
            let placed = layout.normalized(blocked: blocked)
            if placed.widgets.count < layout.widgets.count {
                log.notice("\(layout.widgets.count - placed.widgets.count, privacy: .public) widgets don't fit on \(screen.localizedName, privacy: .public)")
            }
            for widget in placed.widgets {
                guard let kind = WidgetCatalog.kind(widget.kind), kind.privacy(for: widget, on: .lockScreen) != .hidden else { continue }
                let frame = geometry.frame(of: widget)
                // Grid frames have their origin at the top left; AppKit's screen coordinates at the bottom left.
                let windowFrame = CGRect(x: screen.frame.minX + frame.minX, y: screen.frame.maxY - frame.maxY,
                                         width: frame.width, height: frame.height)
                let panel = WidgetPanel(frame: windowFrame, content: WidgetView(widget: widget, surface: .lockScreen)
                    .environment(nowPlaying)
                    .environment(battery))
                panel.level = Self.windowLevel
                panel.canBecomeVisibleWithoutLogin = true
                panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
                space.add(windowNumber: panel.windowNumber)
                panel.orderFrontRegardless()
                panels.append(panel)
            }
        }
        log.notice("Showing \(self.panels.count, privacy: .public) widgets (\(reason, privacy: .public))")
        confirmShown()
    }

    private func hide() {
        guard !panels.isEmpty else { return }
        panels.forEach { $0.close() }
        panels.removeAll()
        log.notice("Widgets hidden")
    }

    /// The window server lists new windows a moment after they're ordered in, so this checks a second later.
    private func confirmShown() {
        let expected = panels
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, self.panels == expected, !expected.isEmpty else { return }
            let missing = expected.filter { !$0.isOnScreenNow }.count
            if missing > 0 {
                self.problem = "\(missing) of \(expected.count) widgets didn't appear on the lock screen"
                self.log.error("\(missing, privacy: .public) of \(expected.count, privacy: .public) widgets aren't on screen")
            } else {
                self.problem = nil
            }
        }
    }

    @discardableResult
    private func prepareSpace() -> LockScreenSpace? {
        if let space { return space }
        do {
            let space = try LockScreenSpace()
            self.space = space
            log.notice("Lock screen space \(space.spaceID, privacy: .public) ready")
            return space
        } catch {
            problem = "Lock screen widgets aren't available: \(error)"
            log.error("SkyLight unavailable: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private func observeSystemEvents() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isDisplayAsleep = true
                self?.refresh()
            }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isDisplayAsleep = false
                self?.refresh()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layoutChanged() }
        })
    }
}
