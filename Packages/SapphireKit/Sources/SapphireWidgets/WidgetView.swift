import AppKit
import SapphireCore
import SwiftUI

/// A placed widget, drawn as a frosted-glass card. Hosts put one of these in each widget's window.
///
/// Widgets read shared services from the environment, so the host has to provide a `NowPlayingState` and a
/// `BatteryState`.
public struct WidgetView: View {
    public static let cornerRadius: CGFloat = 24

    let widget: WidgetInstance
    let surface: Surface
    let isPreview: Bool
    /// Set by the widget when it has nothing to show and was asked to disappear then.
    @State private var hidesItself = false
    @State private var appearedAt: Date?

    /// Previews, which are scaled down, draw a plain translucent card instead of blurring what's behind the window:
    /// the blur is an AppKit view, which doesn't scale with the SwiftUI around it. They also fade a widget that has
    /// hidden itself, rather than leave a gap, so it can still be arranged.
    public init(widget: WidgetInstance, surface: Surface, isPreview: Bool = false) {
        self.widget = widget
        self.surface = surface
        self.isPreview = isPreview
    }

    public var body: some View {
        card
            .onAppear { appearedAt = .now }
            .onPreferenceChange(WidgetHiddenKey.self) { hidden in
                // Whether it starts out hidden is settled without a fade, so locking the screen with nothing
                // playing doesn't flash the widget. The first update from a player can take a moment to arrive.
                let isSettling = appearedAt.map { Date.now.timeIntervalSince($0) < 1 } ?? true
                withAnimation(isSettling ? nil : .easeInOut(duration: 0.4)) { hidesItself = hidden }
            }
            .opacity(hidesItself ? (isPreview ? 0.4 : 0) : 1)
            .overlay {
                if hidesItself, isPreview {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.white)
                }
            }
            .allowsHitTesting(!hidesItself)
    }

    private var card: some View {
        Group {
            if let kind = WidgetCatalog.kind(widget.kind) {
                kind.makeView(options: widget.options,
                              context: WidgetContext(size: widget.size, surface: surface,
                                                     privacy: kind.privacy(for: widget, on: surface)))
            } else {
                // Written by a newer Sapphire, or a widget that was removed.
                Label("Unknown widget", systemImage: "questionmark.square.dashed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !isPreview {
                GlassBackground()
            } else {
                Color.white.opacity(0.14)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(0.08))
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

/// Whether a widget has hidden itself, for example Now Playing when nothing plays. Any part of it can say so.
struct WidgetHiddenKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension View {
    func widgetHidden(_ hidden: Bool) -> some View {
        preference(key: WidgetHiddenKey.self, value: hidden)
    }
}

/// Blurs whatever is behind the window: the lock screen or the wallpaper. Kept active even though widget windows
/// never become key, which would otherwise turn the blur off.
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
