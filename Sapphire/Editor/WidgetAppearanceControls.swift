import SapphireCore
import SapphireWidgets
import SwiftUI

/// The widget's layouts for its size, each drawn small with what it shows right now, to pick one by clicking it.
struct LayoutPicker: View {
    @Environment(LayoutModel.self) private var layouts
    let widget: WidgetInstance
    let kind: WidgetKind
    let surface: Surface

    var body: some View {
        let picked = kind.variant(of: widget)
        let size = widget.size.points
        // Medium widgets are wide, so one to a row; the squarer sizes go two or three across.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: widget.size == .medium ? 200 : 92), spacing: 10)], spacing: 12) {
            ForEach(kind.variants(for: widget.size)) { variant in
                let isPicked = variant.id == picked
                Button {
                    layouts.setVariant(variant.id, for: widget.id, on: surface)
                } label: {
                    VStack(spacing: 6) {
                        WidgetThumbnail(widget: widget.withVariant(variant.id), surface: surface, naturalSize: size)
                            .padding(6)
                            .background(LockScreenBackdrop.wallpaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
    let surface: Surface
    let naturalSize: CGSize

    var body: some View {
        GeometryReader { proxy in
            WidgetView(widget: widget, surface: surface, isPreview: true)
                .frame(width: naturalSize.width, height: naturalSize.height)
                .scaleEffect(proxy.size.width / max(naturalSize.width, 1), anchor: .topLeading)
        }
        .aspectRatio(naturalSize.width / max(naturalSize.height, 1), contentMode: .fit)
        // Its buttons would otherwise take the click meant for picking it.
        .allowsHitTesting(false)
    }
}

/// The background's style and colour.
struct BackgroundControls: View {
    @Environment(LayoutModel.self) private var layouts
    let widget: WidgetInstance
    let surface: Surface

    /// What a tint starts as when it's turned on: a soft blue.
    static let starterTint = RGBAColor(red: 0.25, green: 0.45, blue: 1, opacity: 0.35)

    private var background: WidgetBackground { widget.background ?? .standard }

    var body: some View {
        Picker("Style", selection: Binding { background.style } set: { style in
            change { $0.style = style }
        }) {
            ForEach(WidgetBackground.Style.allCases, id: \.self) { style in
                Text(style.displayName).tag(style)
            }
        }
        // A monochrome widget has a dark tint of its own, so its colours can't be changed; they're kept for later.
        Group {
            switch background.style {
            case .solid:
                ColorPicker("Color", selection: colorBinding(default: WidgetBackground.defaultSolidColor), supportsOpacity: true)
            case .none:
                EmptyView()
            default:
                Toggle("Tint", isOn: Binding { background.tint != nil } set: { isOn in
                    change { $0.tint = isOn ? Self.starterTint : nil }
                })
                if background.tint != nil {
                    ColorPicker("Tint color", selection: colorBinding(default: Self.starterTint), supportsOpacity: true)
                }
            }
        }
        .disabled(widget.isMonochrome)
        if widget.background != nil {
            Button("Use Standard Background") {
                layouts.setBackground(nil, for: widget.id, on: surface)
            }
        }
    }

    private func colorBinding(default fallback: RGBAColor) -> Binding<Color> {
        Binding {
            Color(background.tint ?? fallback)
        } set: { color in
            guard let tint = RGBAColor(color) else { return }
            change { $0.tint = tint }
        }
    }

    private func change(_ edit: (inout WidgetBackground) -> Void) {
        var background = background
        edit(&background)
        layouts.setBackground(background, for: widget.id, on: surface)
    }
}

/// One background for every widget on the surface. Each control shows what the widgets share, and a change goes to
/// all of them; changing the style keeps each widget's tint.
struct SurfaceBackgroundControls: View {
    @Environment(LayoutModel.self) private var layouts
    let surface: Surface

    private var widgets: [WidgetInstance] { layouts.document[surface].widgets }
    private var backgrounds: [WidgetBackground] { widgets.map { $0.background ?? .standard } }

    /// The value every widget has, or `nil` if they differ.
    private func shared<Value: Equatable>(_ value: (WidgetBackground) -> Value) -> Value? {
        guard let first = backgrounds.first.map(value), backgrounds.allSatisfy({ value($0) == first }) else { return nil }
        return first
    }

    var body: some View {
        let style = shared(\.style)
        Picker("Style", selection: Binding<WidgetBackground.Style?> { style } set: { picked in
            guard let picked else { return }
            layouts.updateBackgrounds(on: surface) { $0.style = picked }
        }) {
            if style == nil {
                Text("Mixed").tag(Optional<WidgetBackground.Style>.none)
            }
            ForEach(WidgetBackground.Style.allCases, id: \.self) { style in
                Text(style.displayName).tag(Optional(style))
            }
        }
        Group {
            // Mixed styles get the tint, which a solid widget takes as its colour.
            switch style {
            case .some(.solid):
                ColorPicker("Color", selection: colorBinding(default: WidgetBackground.defaultSolidColor), supportsOpacity: true)
            case .some(.none):
                EmptyView()
            default:
                Toggle("Tint", isOn: Binding { backgrounds.allSatisfy { $0.tint != nil } } set: { isOn in
                    layouts.updateBackgrounds(on: surface) { $0.tint = isOn ? BackgroundControls.starterTint : nil }
                })
                if backgrounds.contains(where: { $0.tint != nil }) {
                    ColorPicker("Tint color", selection: colorBinding(default: BackgroundControls.starterTint), supportsOpacity: true)
                }
            }
        }
        // Monochrome widgets draw neutral glass, so colours would change nothing that shows.
        .disabled(widgets.allSatisfy(\.isMonochrome))
        if widgets.contains(where: { $0.background != nil }) {
            Button("Use Standard Background for All") {
                layouts.updateBackgrounds(on: surface) { $0 = .standard }
            }
        }
    }

    /// Shows the tint they share, or the first one there is; a new colour goes to every widget.
    private func colorBinding(default fallback: RGBAColor) -> Binding<Color> {
        Binding {
            let tint: RGBAColor? = shared(\.tint) ?? backgrounds.lazy.compactMap(\.tint).first
            return Color(tint ?? fallback)
        } set: { color in
            guard let tint = RGBAColor(color) else { return }
            layouts.updateBackgrounds(on: surface) { $0.tint = tint }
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

extension WidgetInstance {
    func withVariant(_ variant: String) -> WidgetInstance {
        var widget = self
        widget.variants[size] = variant
        return widget
    }
}
