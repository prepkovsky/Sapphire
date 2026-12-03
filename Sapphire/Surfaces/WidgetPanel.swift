import AppKit
import SwiftUI

/// The window for one widget: borderless and transparent, and never key or main, so typing keeps going where it
/// was going. On the lock screen, that's the password field.
final class WidgetPanel: NSPanel {
    init(frame: CGRect, content: some View) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        let hostingView = FirstClickHostingView(rootView: AnyView(content))
        // Keep the window the size of its grid cells instead of the view's ideal size.
        hostingView.sizingOptions = []
        contentView = hostingView
        setFrame(frame, display: false)
    }

    /// Swaps what the window shows. The widget keeps what it was doing, such as a running timer or a graph's
    /// history, when it's still the same kind of view.
    func setContent(_ content: some View) {
        (contentView as? FirstClickHostingView<AnyView>)?.rootView = AnyView(content)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// A closed window's views don't disappear while something still holds the window, so the widget would keep
    /// what it uses running, such as the now-playing adapter. Taking the views out ends that either way.
    override func close() {
        super.close()
        contentView = nil
    }

    /// Whether the window server is actually drawing the window. On the lock screen, SkyLight's return values can't
    /// tell whether moving a window there worked, so this is the check.
    var isOnScreenNow: Bool {
        let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(windowNumber)) as? [[String: Any]])?.first
        return info?[kCGWindowIsOnscreen as String] as? Bool ?? false
    }
}

/// A widget's window, for its content to reach once both exist, without keeping it alive.
final class PanelReference {
    weak var panel: WidgetPanel?

    /// For a widget that hid itself, such as Now Playing with nothing loaded: its window lets clicks through to
    /// what's behind it until it comes back.
    func widgetHidden(_ hidden: Bool) {
        panel?.ignoresMouseEvents = hidden
    }
}

/// Widget windows are never key, so without this the first click would be swallowed instead of pressing the button.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
