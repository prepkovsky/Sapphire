#if DEBUG
import AppKit
import SwiftUI

/// A small panel for the lock screen test, on the left of the screen, away from the clock and the password field.
final class LockScreenTestPanel: NSPanel {
    init(screen: NSScreen, content: some View) {
        let size = CGSize(width: 340, height: 190)
        let frame = CGRect(origin: CGPoint(x: screen.frame.minX + 48, y: screen.frame.midY - size.height / 2), size: size)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)

        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        canBecomeVisibleWithoutLogin = true
        appearance = NSAppearance(named: .darkAqua)
        // Same level and behavior as SkyLightWindow, whose setup is known to work on the lock screen.
        level = NSWindow.Level(rawValue: Int(Int32.max - 2))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        contentView = FirstClickHostingView(rootView: content)
    }

    // Never key or main: the password field must keep the keyboard.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The panel is never key, so without this the first click would be swallowed instead of pressing the button.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Behind-window blur kept active even though the panel is never key: what frosted widgets would use.
struct BlurBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct LockScreenTestView: View {
    let test: LockScreenTest
    let screenName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Sapphire lock screen test", systemImage: "sparkles")
                .font(.headline)
            // Ticks every second, which shows whether the panel keeps redrawing while the Mac is locked.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(context.date, format: .dateTime.hour().minute().second())
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            Text("\(screenName) · \(test.isLocked ? "locked" : "unlocked")")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Tap me (\(test.tapCount))") {
                test.tap(on: screenName)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BlurBackground())
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}
#endif
