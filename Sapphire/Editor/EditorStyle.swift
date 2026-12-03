import SwiftUI

/// How much the editor shows around the widgets, picked in its toolbar: just what's needed for working fast, the
/// usual hints and colours, or a richer look with the wallpaper all around.
enum EditorStyle: String, CaseIterable, Identifiable, Codable {
    case minimal, standard, maximal

    static let key = "Editor.style"

    var id: Self { self }

    var displayName: String {
        switch self {
        case .minimal: "Minimal"
        case .standard: "Standard"
        case .maximal: "Maximal"
        }
    }

    var symbol: String {
        switch self {
        case .minimal: "square"
        case .standard: "square.grid.2x2"
        case .maximal: "sparkles.rectangle.stack"
        }
    }

    var summary: String {
        switch self {
        case .minimal: "Just the widgets and their settings, without hints or explanations."
        case .standard: "Coloured icons, hints and explanations."
        case .maximal: "Widget cards, your wallpaper all around, and settings in each widget's colour."
        }
    }

    /// Whether hints and the explanations under settings show.
    var explains: Bool { self != .minimal }
}

extension EnvironmentValues {
    @Entry var editorStyle = EditorStyle.standard
}

/// An explanation under a setting, left out in the minimal style. Settings whose note says what leaves the Mac, or
/// states something the user needs, keep a plain `Text`.
struct Explanation: View {
    @Environment(\.editorStyle) private var style
    private let text: Text

    init(_ key: LocalizedStringKey) {
        text = Text(key)
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ string: S) {
        text = Text(string)
    }

    var body: some View {
        if style.explains { text }
    }
}

/// A widget's symbol on its colour, as in the library: a tile with a soft gradient, or in the minimal style the
/// symbol alone in its colour.
struct WidgetIcon: View {
    @Environment(\.editorStyle) private var style
    let symbol: String
    let color: Color
    var size: CGFloat = 28

    var body: some View {
        if style == .minimal {
            Image(systemName: symbol)
                .font(.system(size: size * 0.55, weight: .medium))
                .foregroundStyle(color)
                .frame(width: size * 0.75, height: size * 0.75)
        } else {
            Image(systemName: symbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)
                .frame(width: size, height: size)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        }
    }
}

/// The top of the inspector: what's being edited, with its icon, or in the maximal style a banner in its colour.
struct InspectorHeader: View {
    @Environment(\.editorStyle) private var style
    let title: String
    let subtitle: String
    let symbol: String
    let color: Color

    var body: some View {
        if style == .maximal {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.bold))
                    Text(subtitle).font(.callout).opacity(0.8)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(color.prefersDarkText ? Color.black.opacity(0.78) : .white)
            .padding(12)
            .background {
                shape.fill(color.gradient)
                shape.fill(LinearGradient(colors: [.white.opacity(0.25), .clear], startPoint: .top, endPoint: .center))
            }
            .shadow(color: color.opacity(0.4), radius: 10, y: 4)
        } else {
            HStack(spacing: 10) {
                WidgetIcon(symbol: symbol, color: color, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
