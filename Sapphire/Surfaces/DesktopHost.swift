import AppKit
import OSLog
import SapphireCore
import SapphireWidgets
import SwiftUI

/// Shows the desktop layout on every display: one window per widget, just above Finder's desktop icons and behind
/// every app window, on every Space (Spike W). Behind the icons, Finder would take every click. The windows never
/// become key, so typing keeps going to the app in front.
///
/// Nothing is drawn while the Mac is locked or the display is asleep.
@Observable
final class DesktopHost {
    var isEnabled = UserDefaults.standard.object(forKey: DesktopHost.enabledKey) as? Bool ?? true {
        didSet { if isEnabled != oldValue { enabledChanged() } }
    }

    @ObservationIgnored private let lockState: LockStateMonitor
    @ObservationIgnored private let layouts: LayoutModel
    @ObservationIgnored private let widgets: WidgetServices
    /// What each window shows, and on which screen.
    @ObservationIgnored private var entries: [Entry] = []
    @ObservationIgnored private var isShowing = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var isDisplayAsleep = false

    private static let enabledKey = "DesktopWidgets.enabled"
    private static let windowLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "DesktopHost")

    init(lockState: LockStateMonitor, layouts: LayoutModel, widgets: WidgetServices) {
        self.lockState = lockState
        self.layouts = layouts
        self.widgets = widgets
        lockState.addHandler { [weak self] _ in self?.refresh() }
        layouts.addHandler { [weak self] surface in
            if surface == .desktop { self?.update(reason: "layout changed") }
        }
        observeSystemEvents()
        refresh()
    }

    private struct Entry {
        let panel: WidgetPanel
        let widget: WidgetInstance
        let screen: NSScreen
    }

    private func refresh() {
        let shows = isEnabled && !lockState.isLocked && !isDisplayAsleep
        guard shows != isShowing else { return }
        isShowing = shows
        if shows {
            update(reason: "shown")
        } else {
            entries.forEach { $0.panel.close() }
            entries.removeAll()
            log.notice("Widgets hidden")
        }
    }

    private func enabledChanged() {
        UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
        log.notice("Desktop widgets \(self.isEnabled ? "on" : "off", privacy: .public)")
        refresh()
    }

    /// Brings the windows in line with the layout and the screens. Every widget still there keeps its window, and
    /// one that changed is redrawn in it: rebuilding a window would restart what it shows, and flash while typing a
    /// note in the editor.
    private func update(reason: String) {
        guard isShowing else { return }
        var unused = entries
        var updated: [Entry] = []
        for (widget, screen, windowFrame) in plan() {
            if let index = unused.firstIndex(where: { $0.widget.id == widget.id && $0.screen == screen }) {
                let entry = unused.remove(at: index)
                if entry.panel.frame != windowFrame { entry.panel.setFrame(windowFrame, display: true) }
                if entry.widget.withCenter(.zero) != widget.withCenter(.zero) {
                    entry.panel.setContent(content(for: widget, in: entry.panel))
                    entry.panel.hasShadow = WidgetView.castsWindowShadow(widget)
                }
                updated.append(Entry(panel: entry.panel, widget: widget, screen: screen))
                continue
            }
            updated.append(makeEntry(widget, on: screen, frame: windowFrame))
        }
        unused.forEach { $0.panel.close() }
        entries = updated
        log.notice("Showing \(self.entries.count, privacy: .public) widgets (\(reason, privacy: .public))")
    }

    /// Every widget to show, on every screen, with its window's frame.
    private func plan() -> [(widget: WidgetInstance, screen: NSScreen, windowFrame: CGRect)] {
        let layout = layouts.document.desktop
        return NSScreen.screens.flatMap { screen in
            let screenSpace = screen.layoutSpace(for: .desktop)
            let placed = layout.shown(in: screenSpace)
            if placed.widgets.count < layout.widgets.count {
                log.notice("\(layout.widgets.count - placed.widgets.count, privacy: .public) widgets don't fit on \(screen.localizedName, privacy: .public)")
            }
            return placed.widgets.map { ($0, screen, screen.windowFrame(for: screenSpace.frame(of: $0))) }
        }
    }

    private func content(for widget: WidgetInstance, in panel: WidgetPanel?) -> some View {
        let reference = PanelReference()
        reference.panel = panel
        return WidgetView(widget: widget, surface: .desktop, onHiddenChange: reference.widgetHidden)
            .widgetServices(widgets)
    }

    private func makeEntry(_ widget: WidgetInstance, on screen: NSScreen, frame: CGRect) -> Entry {
        let panel = WidgetPanel(frame: frame, content: EmptyView())
        panel.setContent(content(for: widget, in: panel))
        panel.hasShadow = WidgetView.castsWindowShadow(widget)
        panel.level = Self.windowLevel
        // On every Space, and left in place by Mission Control and Show Desktop.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.orderFrontRegardless()
        return Entry(panel: panel, widget: widget, screen: screen)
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
            MainActor.assumeIsolated { self?.update(reason: "screens changed") }
        })
    }
}
