import SapphireCore
import SapphireWidgets
import SwiftUI

/// The widget's layouts for its size, each drawn small with what it shows right now, to pick one by clicking it.
struct LayoutPicker: View {
    @Environment(LayoutModel.self) private var layouts
    let widget: WidgetInstance
    let kind: WidgetKind
    let target: LayoutTarget
    let theme: Theme

    var body: some View {
        let picked = kind.variant(of: widget)
        let size = widget.size.points
        // Medium widgets are wide, so one to a row; the squarer sizes go two or three across.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: widget.size == .medium ? 200 : 92), spacing: 10)], spacing: 12) {
            ForEach(kind.variants(for: widget.size)) { variant in
                let isPicked = variant.id == picked
                Button {
                    layouts.setVariant(variant.id, for: widget.id, on: target)
                } label: {
                    VStack(spacing: 6) {
                        WidgetThumbnail(widget: widget.withVariant(variant.id), theme: theme, surface: target.surface, naturalSize: size)
                            .padding(6)
                            .background { WallpaperView().clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isPicked ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isPicked ? 2.5 : 1)
                            }
                        Text(variant.displayName)
                            .font(.caption.weight(isPicked ? .semibold : .regular))
                            .foregroundStyle(isPicked ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(variant.displayName)
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// A widget drawn at its real size, then scaled down to the width it's given.
struct WidgetThumbnail: View {
    let widget: WidgetInstance
    let theme: Theme
    let surface: Surface
    let naturalSize: CGSize

    var body: some View {
        GeometryReader { proxy in
            WidgetView(widget: widget, theme: theme, surface: surface, isPreview: true)
                .frame(width: naturalSize.width, height: naturalSize.height)
                .scaleEffect(proxy.size.width / max(naturalSize.width, 1), anchor: .topLeading)
        }
        .aspectRatio(naturalSize.width / max(naturalSize.height, 1), contentMode: .fit)
        // Its buttons would otherwise take the click meant for picking it.
        .allowsHitTesting(false)
    }
}

/// A background's style and colour: the theme's, or a widget's own. Colours can't be changed while the widget is
/// monochrome, which draws neutral glass instead; they're kept for when it's in colour again.
struct BackgroundEditor: View {
    let background: WidgetBackground
    var colorsDisabled = false
    let change: (WidgetBackground) -> Void

    var body: some View {
        Picker("Style", selection: Binding { background.style } set: { style in
            edit { $0.style = style }
        }) {
            ForEach(WidgetBackground.Style.allCases, id: \.self) { style in
                Text(style.displayName).tag(style)
            }
        }
        Group {
            switch background.style {
            case .none:
                EmptyView()
            case .solid:
                sourcePicker
                color(default: WidgetBackground.defaultSolidColor)
            default:
                Toggle("Tint", isOn: Binding { background.tint != nil } set: { isOn in
                    edit {
                        $0.tint = isOn ? WidgetBackground.starterTint : nil
                        if !isOn { $0.tintSource = .custom }
                    }
                })
                if background.tint != nil {
                    sourcePicker
                    color(default: WidgetBackground.starterTint)
                }
            }
        }
        .disabled(colorsDisabled)
    }

    private var sourcePicker: some View {
        Picker("Color from", selection: Binding { background.tintSource } set: { source in
            edit { $0.tintSource = source }
        }) {
            ForEach(WidgetBackground.TintSource.allCases, id: \.self) { source in
                Text(source.displayName).tag(source)
            }
        }
    }

    /// The colour itself, or for one taken from the wallpaper or artwork, how strong it is.
    @ViewBuilder
    private func color(default fallback: RGBAColor) -> some View {
        if background.tintSource == .custom {
            ColorPicker(background.style == .solid ? "Color" : "Tint color", selection: Binding {
                Color(background.tint ?? fallback)
            } set: { color in
                guard let tint = RGBAColor(color) else { return }
                edit { $0.tint = tint }
            }, supportsOpacity: true)
        } else {
            LabeledContent("Strength") {
                Slider(value: Binding {
                    (background.tint ?? fallback).opacity
                } set: { opacity in
                    edit { $0.tint = RGBAColor(red: ($0.tint ?? fallback).red, green: ($0.tint ?? fallback).green,
                                               blue: ($0.tint ?? fallback).blue, opacity: opacity) }
                }, in: 0.1...1)
            }
        }
    }

    private func edit(_ edit: (inout WidgetBackground) -> Void) {
        var background = background
        edit(&background)
        change(background)
    }
}

/// How round a card's corners are, in whole points: the theme's, or a widget's own.
struct CornerSlider: View {
    let radius: Double
    let change: (Double) -> Void

    var body: some View {
        LabeledContent {
            HStack {
                Slider(value: Binding { radius } set: { change($0.rounded()) }, in: Theme.cornerRadiusRange)
                Text("\(Int(radius)) pt")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
            }
        } label: {
            Text("Corners")
        }
    }
}

/// The fonts, each as a sample drawn in it, to pick one by clicking it. `nil` picks none, for widgets that differ.
struct FontPicker: View {
    let selection: WidgetFont?
    let pick: (WidgetFont) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(WidgetFont.allCases, id: \.self) { font in
                let isPicked = font == selection
                Button {
                    pick(font)
                } label: {
                    VStack(spacing: 4) {
                        Text(font == .standard ? "12" : "Aa")
                            .font(.system(size: 20, weight: .semibold, design: font.design ?? .rounded))
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(isPicked ? Color.accentColor : .clear, lineWidth: 2)
                            }
                        Text(font.displayName)
                            .font(.caption.weight(isPicked ? .semibold : .regular))
                            .foregroundStyle(isPicked ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(font.displayName)
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

extension WidgetFont {
    var displayName: String {
        switch self {
        case .standard: "Standard"
        case .rounded: "Rounded"
        case .serif: "Serif"
        case .monospaced: "Mono"
        }
    }
}

extension WidgetBackground.Style {
    var displayName: String {
        switch self {
        case .frosted: "Frosted"
        case .glass: "Glass"
        case .clear: "Clear Glass"
        case .solid: "Solid"
        case .none: "None"
        }
    }

    var summary: String {
        switch self {
        case .frosted: "A strong blur of what's behind the widget."
        case .glass: "Liquid Glass on macOS 26 and later; a lighter blur on earlier versions."
        case .clear: "See-through glass that barely blurs, like iPhone notifications. Liquid Glass on macOS 26 and later."
        case .solid: "A plain colour. Lower its opacity to let the wallpaper show through."
        case .none: "No card, just the content, with a soft shadow so it reads over any wallpaper."
        }
    }
}

extension WidgetBackground.TintSource {
    var displayName: String {
        switch self {
        case .custom: "Picked Color"
        case .wallpaper: "Wallpaper"
        case .artwork: "Album Artwork"
        }
    }

    var summary: String {
        switch self {
        case .custom: ""
        case .wallpaper: " The colour comes from your wallpaper."
        case .artwork: " The colour comes from the cover of what's playing, and fades to each new song's; with nothing playing, from your wallpaper."
        }
    }
}

extension WidgetInstance {
    func withVariant(_ variant: String) -> WidgetInstance {
        var widget = self
        widget.variants[size] = variant
        return widget
    }
}
