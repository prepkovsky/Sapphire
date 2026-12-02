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
    private static let starterTint = RGBAColor(red: 0.25, green: 0.45, blue: 1, opacity: 0.35)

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
