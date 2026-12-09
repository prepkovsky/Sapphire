import AppKit
import NowPlayingKit
import SapphireCore
import SwiftUI

/// A placed widget, drawn as its surface's theme says, with whatever the widget sets for itself. Hosts put one of
/// these in each widget's window.
///
/// Widgets read shared services from the environment, so the host has to provide them all, `ThemeColors` among them.
/// They draw in `Color.primary`, which is white, or black on a light background.
public struct WidgetView: View {
    let widget: WidgetInstance
    let theme: Theme
    let surface: Surface
    let isPreview: Bool
    /// Fades a widget that has hidden itself rather than removing it, so it can still be arranged.
    let fadesWhenHidden: Bool
    /// Tells the host when the widget hides itself or comes back, so its window can let clicks through meanwhile.
    let onHiddenChange: (@MainActor (Bool) -> Void)?
    /// Set by the widget when it has nothing to show and was asked to disappear then.
    @State private var hidesItself = false
    @State private var appearedAt: Date?
    @Environment(ThemeColors.self) private var themeColors
    @Environment(NowPlayingState.self) private var nowPlaying

    /// Previews, which are scaled down, draw their background without blurring what's behind the window: the blur
    /// is an AppKit view, which doesn't scale with the SwiftUI around it. They also fade a widget that has hidden
    /// itself, rather than leave a gap, so it can still be arranged; `fadesWhenHidden` does that on a real surface.
    public init(widget: WidgetInstance, theme: Theme, surface: Surface, isPreview: Bool = false, fadesWhenHidden: Bool? = nil,
                onHiddenChange: (@MainActor (Bool) -> Void)? = nil) {
        self.widget = widget
        self.theme = theme
        self.surface = surface
        self.isPreview = isPreview
        self.fadesWhenHidden = fadesWhenHidden ?? isPreview
        self.onHiddenChange = onHiddenChange
    }

    public var body: some View {
        card
            .onAppear { appearedAt = .now }
            .onPreferenceChange(WidgetHiddenKey.self) { hidden in
                // Whether it starts out hidden is settled without a fade, so locking the screen with nothing
                // playing doesn't flash the widget. The first update from a player can take a moment to arrive.
                let isSettling = appearedAt.map { Date.now.timeIntervalSince($0) < 1 } ?? true
                withAnimation(isSettling ? nil : .easeInOut(duration: 0.4)) { hidesItself = hidden }
                onHiddenChange?(hidden)
            }
            .opacity(hidesItself ? (fadesWhenHidden ? 0.4 : 0) : 1)
            .overlay {
                if hidesItself, fadesWhenHidden {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.white)
                        .shadow(radius: 4)
                }
            }
            .allowsHitTesting(!hidesItself)
            .modifier(TintSourceUse(source: appearance.background.hasColor ? appearance.background.tintSource : nil))
    }

    private var appearance: WidgetAppearance { theme.appearance(of: widget) }

    /// As drawn, with a tint taken from the wallpaper or what's playing. Read only for such a tint, so other widgets
    /// aren't redrawn with each song.
    private var background: WidgetBackground {
        let background = appearance.background
        switch background.tintSource {
        case .custom:
            return background
        case .wallpaper:
            return background.withTintColor(wallpaper: themeColors.wallpaper, artwork: nil)
        case .artwork:
            return background.withTintColor(wallpaper: themeColors.wallpaper, artwork: themeColors.color(ofArtwork: nowPlaying.artwork))
        }
    }

    private var card: some View {
        let appearance = appearance
        let background = background
        let shape = RoundedRectangle(cornerRadius: appearance.cornerRadius, style: .continuous)
        let kind = WidgetCatalog.kind(widget.kind)
        let keepsArtworkInColor = appearance.keepsArtworkInColor && kind?.showsArtwork == true
        return Group {
            if let kind {
                kind.makeView(options: widget.options,
                              context: WidgetContext(size: widget.size, variant: kind.variant(of: widget), surface: surface,
                                                     privacy: kind.privacy(for: widget, on: surface)))
            } else {
                // Written by a newer Sapphire, or a widget that was removed.
                Label("Unknown widget", systemImage: "questionmark.square.dashed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Widgets give their accents the text's colour themselves; this turns the rest, such as artwork, grey. One
        // whose cover keeps its colour greys anything else in colour itself (see `SapphireWidget.showsArtwork`).
        .grayscale(appearance.isMonochrome && !keepsArtworkInColor ? 1 : 0)
        .environment(\.isWidgetMonochrome, appearance.isMonochrome)
        // Reaches text whose font leaves the design open; `widgetFont` takes it for text that sets its own.
        .fontDesign(appearance.font.design)
        .environment(\.widgetFontDesign, appearance.font.design)
        // With no card behind it, a shadow keeps the content readable over any wallpaper.
        .shadow(color: .black.opacity(background.style == .none ? 0.5 : 0), radius: 4, y: 1)
        .background {
            CardBackground(background: background, cornerRadius: appearance.cornerRadius, isPreview: isPreview)
                // A new song's colour fades in rather than flashing.
                .animation(.easeInOut(duration: 0.8), value: background.tint)
        }
        .clipShape(shape)
        .overlay {
            if background.isNeutralGlass {
                // A soft rim, brightest where light would catch the top edge of the glass.
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0.02)],
                                                  startPoint: .top, endPoint: .bottom))
            } else if let edge = edgeOpacity {
                shape.strokeBorder(.white.opacity(edge))
            }
        }
        // A window's edge would cut a drawn shadow off, so on the lock screen and the desktop the window casts it
        // instead (see `castsWindowShadow`).
        .shadow(color: .black.opacity(isPreview && appearance.castsShadow ? 0.25 : 0), radius: 14, y: 14)
        .background {
            if !isPreview, appearance.castsShadow { WindowShadowRefresher(isHidden: hidesItself) }
        }
        .foregroundStyle(Color.primary)
        .environment(\.colorScheme, background.prefersDarkContent ? .light : .dark)
        .environment(\.isWidgetPreview, isPreview)
    }

    /// Whether a widget's window should cast a shadow, which the card can't draw itself without the window's edge
    /// cutting it off: under neutral glass, or when the theme gives cards one.
    public static func castsWindowShadow(_ widget: WidgetInstance, theme: Theme) -> Bool {
        theme.appearance(of: widget).castsShadow
    }

    /// A faint rim around the card; brighter on glass, which has no colour of its own to show its edge.
    private var edgeOpacity: Double? {
        switch background.style {
        case .frosted, .solid: 0.08
        case .glass, .clear: isPreview ? 0.3 : nil
        case .none: nil
        }
    }
}

/// What the card's content sits on: the style the user picked, with their tint, or for a monochrome widget neutral
/// glass (see `WidgetBackground.drawn(monochrome:)`).
struct CardBackground: View {
    let background: WidgetBackground
    let cornerRadius: Double
    let isPreview: Bool

    var body: some View {
        if background.isNeutralGlass {
            neutralGlass
        } else {
            styled
        }
    }

    /// A light blur, greyed a little, under a soft white sheen that fades towards the bottom. macOS's blur can't be
    /// made lighter, so it's drawn partly see-through, letting some of the sharp background show.
    private var neutralGlass: some View {
        ZStack {
            if isPreview {
                Color.white.opacity(0.06)
            } else {
                BlurBackground(alpha: 0.7)
            }
            Color(white: 0.5).opacity(0.22)
            LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0)], startPoint: .top, endPoint: .bottom)
        }
    }

    @ViewBuilder
    private var styled: some View {
        switch background.style {
        case .frosted:
            ZStack {
                if isPreview {
                    Color.white.opacity(0.14)
                } else {
                    BlurBackground()
                }
                tintLayer
            }
        case .glass, .clear:
            if !isPreview, #available(macOS 26, *) {
                LiquidGlassBackground(isClear: background.style == .clear, cornerRadius: cornerRadius, tint: tint.map(NSColor.init))
            } else {
                // Before Liquid Glass: a lighter blur, letting more of what's behind show through.
                ZStack {
                    if isPreview {
                        Color.white.opacity(background.style == .clear ? 0.04 : 0.1)
                    } else {
                        BlurBackground(alpha: background.style == .clear ? 0.45 : 0.75)
                    }
                    tintLayer
                }
            }
        case .solid:
            Color(tint ?? WidgetBackground.defaultSolidColor)
        case .none:
            Color.clear
        }
    }

    private var tint: RGBAColor? { background.tint }

    @ViewBuilder
    private var tintLayer: some View {
        if let tint { Color(tint) }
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

extension EnvironmentValues {
    /// Set for a widget shown in black and white. Widgets use `accent(_:)` for their colours.
    @Entry var isWidgetMonochrome = false
    /// The design picked for the widget's text, or `nil` for the widget's own.
    @Entry var widgetFontDesign: Font.Design?
}

extension WidgetFont {
    /// `nil` for the standard font, which leaves each widget its own mix.
    public var design: Font.Design? {
        switch self {
        case .standard: nil
        case .rounded: .rounded
        case .serif: .serif
        case .monospaced: .monospaced
        }
    }
}

extension View {
    /// The system font in `design`, unless another design was picked for the widget. For text whose look depends
    /// on its design, such as rounded figures; other text takes the picked design by itself.
    func widgetFont(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design) -> some View {
        modifier(WidgetFontModifier(size: size, weight: weight, design: design))
    }
}

private struct WidgetFontModifier: ViewModifier {
    @Environment(\.widgetFontDesign) private var picked
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: picked ?? design))
    }
}

extension Color {
    /// An accent such as the date's red, or the text's colour when the widget is monochrome, which grey alone would
    /// leave too dim to read.
    static func accent(_ color: Color, monochrome: Bool) -> Color {
        monochrome ? .primary : color
    }

    public init(_ color: RGBAColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.opacity)
    }
}

extension NSColor {
    convenience init(_ color: RGBAColor) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.opacity)
    }
}

extension RGBAColor {
    /// `nil` for a colour that can't be put into sRGB.
    public init?(_ color: Color) {
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent, opacity: srgb.alphaComponent)
    }
}

/// Blurs whatever is behind the window: the lock screen or the wallpaper. Kept active even though widget windows
/// never become key, which would otherwise turn the blur off.
struct BlurBackground: NSViewRepresentable {
    /// Below 1, some of the sharp background shows through, which reads as a lighter blur.
    var alpha: CGFloat = 1

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.alphaValue = alpha
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.alphaValue = alpha
    }
}

/// A window's shadow follows what it drew when the shadow was last worked out, so this has it worked out again
/// after the widget hides or comes back, once the fade is over.
private struct WindowShadowRefresher: NSViewRepresentable {
    let isHidden: Bool

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        _ = isHidden
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            view.window?.invalidateShadow()
        }
    }
}

/// Liquid Glass over whatever is behind the window, tinted if the user picked a tint.
@available(macOS 26, *)
struct LiquidGlassBackground: NSViewRepresentable {
    let isClear: Bool
    let cornerRadius: Double
    let tint: NSColor?

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        view.cornerRadius = cornerRadius
        view.style = isClear ? .clear : .regular
        view.tintColor = tint
    }
}
