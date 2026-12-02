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
    /// While on, the widgets on the lock screen can be dragged into place. It turns itself off when the Mac
    /// unlocks, since while it's on, a drag anywhere on a widget moves it and its buttons don't work.
    var isArranging = false {
        didSet { if isArranging != oldValue { arrangingChanged() } }
    }
    /// Set when the widgets can't be shown, for the menu.
    private(set) var problem: String?

    @ObservationIgnored private let lockState: LockStateMonitor
    @ObservationIgnored private let layouts: LayoutModel
    @ObservationIgnored private let nowPlaying: NowPlayingState
    @ObservationIgnored private let battery: BatteryState
    @ObservationIgnored private var space: LockScreenSpace?
    @ObservationIgnored private var panels: [WidgetPanel] = []
    /// What each panel shows, and on which screen.
    @ObservationIgnored private var entries: [Entry] = []
    /// One per screen while arranging, under the widgets.
    @ObservationIgnored private var overlays: [(panel: WidgetPanel, screen: NSScreen, model: ArrangeOverlayModel)] = []
    /// The widget being dragged while arranging: where the pointer and its window were when the drag began.
    @ObservationIgnored private var drag: (id: WidgetInstance.ID, screen: NSScreen, mouse: CGPoint, origin: CGPoint)?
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

    private struct Entry {
        let panel: WidgetPanel
        var widget: WidgetInstance
        let screen: NSScreen
    }

    /// Follows the current layout, if the widgets are showing. When only positions changed, as after a drop while
    /// arranging, the windows just move: rebuilding them would restart what they show.
    func layoutChanged() {
        guard !panels.isEmpty else { return }
        let plan = plan()
        let samePanels = plan.count == entries.count && zip(plan, entries).allSatisfy { planned, entry in
            planned.screen == entry.screen && planned.widget.withCenter(.zero) == entry.widget.withCenter(.zero)
        }
        guard samePanels else {
            show(reason: "layout changed")
            return
        }
        for index in entries.indices {
            entries[index].widget = plan[index].widget
            entries[index].panel.setFrame(plan[index].windowFrame, display: true)
        }
    }

    private func refresh() {
        if isEnabled, lockState.isLocked, !isDisplayAsleep {
            show(reason: "locked")
        } else {
            hide()
            if !lockState.isLocked, isArranging { isArranging = false }
        }
    }

    private func arrangingChanged() {
        log.notice("Arranging on the lock screen \(self.isArranging ? "on" : "off", privacy: .public)")
        if !panels.isEmpty { show(reason: isArranging ? "arranging" : "done arranging") }
    }

    private func enabledChanged() {
        UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
        log.notice("Lock screen widgets \(self.isEnabled ? "on" : "off", privacy: .public)")
        refresh()
    }

    /// Every widget to show, on every screen, with its window's frame.
    private func plan() -> [(widget: WidgetInstance, screen: NSScreen, windowFrame: CGRect)] {
        let layout = layouts.document.lockScreen
        return NSScreen.screens.flatMap { screen in
            let screenSpace = LayoutSpace.lockScreen(size: screen.frame.size)
            let placed = layout.shown(in: screenSpace)
            if placed.widgets.count < layout.widgets.count {
                log.notice("\(layout.widgets.count - placed.widgets.count, privacy: .public) widgets don't fit on \(screen.localizedName, privacy: .public)")
            }
            return placed.widgets
                .filter { widget in
                    WidgetCatalog.kind(widget.kind).map { $0.privacy(for: widget, on: .lockScreen) != .hidden } ?? false
                }
                .map { ($0, screen, Self.windowFrame(screenSpace.frame(of: $0), on: screen)) }
        }
    }

    /// Layout frames have their origin at the screen's top left; AppKit's screen coordinates at the bottom left of
    /// the main display.
    private static func windowFrame(_ frame: CGRect, on screen: NSScreen) -> CGRect {
        CGRect(x: screen.frame.minX + frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    }

    private static func layoutFrame(_ windowFrame: CGRect, on screen: NSScreen) -> CGRect {
        CGRect(x: windowFrame.minX - screen.frame.minX, y: screen.frame.maxY - windowFrame.maxY,
               width: windowFrame.width, height: windowFrame.height)
    }

    private func show(reason: String) {
        hide()
        guard let space = prepareSpace() else { return }
        if isArranging {
            for screen in NSScreen.screens {
                let model = ArrangeOverlayModel(space: .lockScreen(size: screen.frame.size))
                let panel = WidgetPanel(frame: screen.frame, content: ArrangeOverlayView(model: model))
                // Clicks go straight through to the lock screen, so the login works as usual.
                panel.ignoresMouseEvents = true
                present(panel, in: space)
                overlays.append((panel, screen, model))
            }
        }
        for (widget, screen, windowFrame) in plan() {
            let id = widget.id
            let content: AnyView = isArranging
                ? AnyView(ArrangeableWidget(widget: widget,
                                            onDrag: { [weak self] in self?.dragChanged(id, on: screen) },
                                            onDrop: { [weak self] in self?.dropped(id, on: screen) }))
                : AnyView(WidgetView(widget: widget, surface: .lockScreen))
            let panel = WidgetPanel(frame: windowFrame, content: content.environment(nowPlaying).environment(battery))
            panel.hasShadow = WidgetView.castsWindowShadow(widget)
            present(panel, in: space)
            panels.append(panel)
            entries.append(Entry(panel: panel, widget: widget, screen: screen))
        }
        log.notice("Showing \(self.panels.count, privacy: .public) widgets (\(reason, privacy: .public))")
        confirmShown()
    }

    private func present(_ panel: WidgetPanel, in space: LockScreenSpace) {
        panel.level = Self.windowLevel
        panel.canBecomeVisibleWithoutLogin = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        space.add(windowNumber: panel.windowNumber)
        panel.orderFrontRegardless()
    }

    private func hide() {
        drag = nil
        overlays.forEach { $0.panel.close() }
        overlays.removeAll()
        guard !panels.isEmpty else { return }
        panels.forEach { $0.close() }
        panels.removeAll()
        entries.removeAll()
        log.notice("Widgets hidden")
    }

    // MARK: Arranging

    /// Moves the dragged widget's window with the pointer, and shows where it would land.
    private func dragChanged(_ id: WidgetInstance.ID, on screen: NSScreen) {
        guard let entry = entry(id, on: screen) else { return }
        // The pointer's place on the screen, not the drag's distance in the view: the view moves with its window.
        let mouse = NSEvent.mouseLocation
        if drag?.id != id || drag?.screen != screen {
            drag = (id, screen, mouse, entry.panel.frame.origin)
        }
        guard let drag else { return }
        entry.panel.setFrameOrigin(CGPoint(x: drag.origin.x + mouse.x - drag.mouse.x, y: drag.origin.y + mouse.y - drag.mouse.y))
        guard let (snapped, fits) = target(of: entry), let overlay = overlay(on: screen) else { return }
        overlay.target = snapped.frame
        overlay.fits = fits
        overlay.guides = snapped
    }

    /// Saves where the widget was dropped, or as near it as it fits; if nowhere near, it goes back.
    private func dropped(_ id: WidgetInstance.ID, on screen: NSScreen) {
        defer {
            drag = nil
            overlay(on: screen)?.clear()
        }
        guard let entry = entry(id, on: screen), let (snapped, _) = target(of: entry) else { return }
        let screenSpace = LayoutSpace.lockScreen(size: screen.frame.size)
        let moved = layouts.moveWidget(id, to: screenSpace.center(of: snapped.frame), on: .lockScreen, in: screenSpace,
                                       reach: LayoutModel.dropReach)
        if !moved, let current = self.entry(id, on: screen) {
            current.panel.setFrame(Self.windowFrame(screenSpace.frame(of: current.widget), on: screen), display: true, animate: true)
        }
    }

    /// Where the dragged widget's window would land on its screen, lined up with the guides unless ⌘ is held.
    private func target(of entry: Entry) -> (snapped: SnapResult, fits: Bool)? {
        let screenSpace = LayoutSpace.lockScreen(size: entry.screen.frame.size)
        let layout = layouts.document.lockScreen.shown(in: screenSpace)
        return layout.dragTarget(for: entry.widget.id, at: Self.layoutFrame(entry.panel.frame, on: entry.screen),
                                 in: screenSpace, snapping: !NSEvent.modifierFlags.contains(.command))
    }

    private func entry(_ id: WidgetInstance.ID, on screen: NSScreen) -> Entry? {
        entries.first { $0.widget.id == id && $0.screen == screen }
    }

    private func overlay(on screen: NSScreen) -> ArrangeOverlayModel? {
        overlays.first { $0.screen == screen }?.model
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
