import AppKit
import SapphireCore
import SapphireWidgets
import SwiftUI

/// The editor's window. Showing it again brings the open one forward.
///
/// The window is rebuilt on every show and dropped on close, so its widgets disappear with it: otherwise a closed
/// editor would keep the now playing adapter running.
@Observable
final class LayoutEditorWindow {
    @ObservationIgnored private var window: NSWindow?
    @ObservationIgnored private var closeObserver: NSObjectProtocol?
    @ObservationIgnored private let layouts: LayoutModel
    @ObservationIgnored private let widgets: WidgetServices
    @ObservationIgnored private let lockScreen: LockScreenHost
    @ObservationIgnored private let desktop: DesktopHost
    @ObservationIgnored private let themes: ThemeLibrary
    @ObservationIgnored private let sharing: Sharing

    init(layouts: LayoutModel, widgets: WidgetServices, lockScreen: LockScreenHost, desktop: DesktopHost, themes: ThemeLibrary,
         sharing: Sharing) {
        self.layouts = layouts
        self.widgets = widgets
        self.lockScreen = lockScreen
        self.desktop = desktop
        self.themes = themes
        self.sharing = sharing
    }

    func show() {
        let window = window ?? makeWindow()
        window.makeKeyAndOrderFront(nil)
        // A menu bar app isn't active by default, so the window would open behind other apps.
        NSApp.activate()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Sapphire"
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.contentMinSize = NSSize(width: 960, height: 560)
        let hostingView = NSHostingView(rootView: content())
        // Lets SwiftUI put the sidebar and inspector buttons in the window's toolbar.
        hostingView.sceneBridgingOptions = [.toolbars, .title]
        window.contentView = hostingView
        window.center()
        window.setFrameAutosaveName("LayoutEditor")
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.windowClosed() }
        }
        self.window = window
        return window
    }

    /// The editor with everything it reads from the environment. `style` sets how much it shows instead of the
    /// style picked in its toolbar.
    func content(editor: EditorModel = EditorModel(), style: EditorStyle? = nil) -> some View {
        withEnvironment(EditorView(editor: editor, style: style))
    }

    /// `view` with everything the editor's views read from the environment.
    func withEnvironment(_ view: some View) -> some View {
        view
            .environment(layouts)
            .widgetServices(widgets)
            .environment(lockScreen)
            .environment(desktop)
            .environment(themes)
            .environment(sharing)
    }

    private func windowClosed() {
        window?.contentView = nil
        window = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
    }
}
