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
    let usesGlass: Bool

    /// `usesGlass: false` draws a plain translucent card instead of blurring what's behind the window, for previews
    /// that are scaled down: the blur is an AppKit view, which doesn't scale with the SwiftUI around it.
    public init(widget: WidgetInstance, surface: Surface, usesGlass: Bool = true) {
        self.widget = widget
        self.surface = surface
        self.usesGlass = usesGlass
    }

    public var body: some View {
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
            if usesGlass {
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
