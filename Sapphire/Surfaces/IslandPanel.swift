import AppKit
import SwiftUI

/// The island's window: a `WidgetPanel` in every way but one. While a note on it is being written, and only then, it
/// can take the keyboard, still without bringing Sapphire to the front.
///
/// That's safe where a widget's window wouldn't be: the island is never on the lock screen. `IslandHost` hides it
/// while the Mac is locked, and ends the writing first.
final class IslandPanel: NSPanel {
    /// Lets the window become key, for the note's text field, while a note is being written (`takeKeyboard()`).
    private(set) var takesKeyboard = false
    /// Whether it had the keyboard since it last gave it up. AppKit then remembers it as the window to make key again
    /// the next time Sapphire is clicked, even once it can't be.
    private var hadKeyboard = false

    /// For Esc, when the text field passes it on.
    var onCancel: (() -> Void)?

    init(frame: CGRect, content: some View) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        let hostingView = FirstClickHostingView(rootView: AnyView(content))
        hostingView.sizingOptions = []
        contentView = hostingView
        setFrame(frame, display: false)
    }

    func setContent(_ content: some View) {
        (contentView as? FirstClickHostingView<AnyView>)?.rootView = AnyView(content)
    }

    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    /// Writing goes on from the end of the note rather than replacing it, which a field taking the keyboard would do
    /// by selecting all of it. A click in the text still puts the caret where it was clicked, after this.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let made = super.makeFirstResponder(responder)
        if made, let editor = firstResponder as? NSTextView {
            editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        }
        return made
    }

    /// Takes the keyboard from the app in front, without bringing Sapphire to the front.
    func takeKeyboard() {
        takesKeyboard = true
        hadKeyboard = true
        makeKey()
    }

    /// Hands the keyboard back to the app in front. A window can't just stop being key, and AppKit would make it key
    /// again on the next click even after another app took the keyboard, so it's taken off the screen and put
    /// straight back, at once, as it was.
    func giveUpKeyboard() {
        takesKeyboard = false
        guard hadKeyboard else { return }
        hadKeyboard = false
        orderOut(nil)
        orderFrontRegardless()
    }

    /// As in `WidgetPanel`: what the island started, such as the now-playing adapter, ends with its window.
    override func close() {
        super.close()
        contentView = nil
    }
}
