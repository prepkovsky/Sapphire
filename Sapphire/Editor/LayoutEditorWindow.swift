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
    @ObservationIgnored private var windowDelegate: EditorWindowDelegate?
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
        let windowDelegate = EditorWindowDelegate(layouts: layouts)
        window.delegate = windowDelegate
        self.windowDelegate = windowDelegate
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
        window?.delegate = nil
        window = nil
        windowDelegate = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
    }
}

/// Gives the editor's window the layouts' undo history, for ⌘Z and ⇧⌘Z in the Edit menu, except while text is being
/// typed: a field then undoes its own typing first, as text fields do everywhere, and the typing is one step in the
/// layouts' history once the field is left.
final class EditorWindowDelegate: NSObject, NSWindowDelegate {
    private let layouts: LayoutModel
    private let typing = UndoManager()
    /// The field `typing` holds the undo for. A field's undo makes no sense in another one, so it's dropped when
    /// typing moves to another field or ends.
    private weak var typedIn: AnyObject?

    init(layouts: LayoutModel) {
        self.layouts = layouts
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        guard let text = window.firstResponder as? NSTextView, text.isEditable else {
            if typedIn != nil { stopTyping() }
            return layouts.undoManager
        }
        // A text field is edited by the window's one shared text view, which stands in for it: the field is its delegate.
        var field: AnyObject = text
        if text.isFieldEditor, let delegate = text.delegate { field = delegate }
        if field !== typedIn {
            stopTyping()
            typedIn = field
        }
        return typing
    }

    private func stopTyping() {
        typing.removeAllActions()
        typedIn = nil
    }
}
