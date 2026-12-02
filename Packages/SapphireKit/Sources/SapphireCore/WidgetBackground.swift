import Foundation

/// What a widget's content sits on.
public struct WidgetBackground: Hashable, Codable, Sendable {
    public enum Style: String, CaseIterable, Sendable {
        /// A strong, dark blur of whatever is behind. The default.
        case frosted
        /// Liquid Glass on macOS 26 and later; a lighter blur before that.
        case glass
        /// See-through glass that barely blurs, like notifications on an iPhone's lock screen.
        case clear
        /// The tint and nothing else, so nothing shows through unless the tint is see-through.
        case solid
        /// No card at all: just the content.
        case none
    }

    public var style: Style
    /// Laid over the background, or the colour of a solid one. Its opacity is how strong it is.
    public var tint: RGBAColor?
    /// How much black is laid over everything, from 0 to 1. Only for drawing a monochrome widget (see
    /// `drawn(monochrome:)`); never saved.
    public var shade: Double = 0

    private enum CodingKeys: String, CodingKey {
        case style, tint
    }

    public init(style: Style = .frosted, tint: RGBAColor? = nil, shade: Double = 0) {
        self.style = style
        self.tint = tint
        self.shade = shade
    }

    public static let standard = WidgetBackground()

    /// A solid background without a tint of its own.
    public static let defaultSolidColor = RGBAColor(red: 0.11, green: 0.11, blue: 0.12, opacity: 0.92)

    /// How much black covers a monochrome widget's glass: enough that it reads as black glass rather than a
    /// darker wallpaper, while still letting some of it through.
    public static let monochromeShade = 0.65

    /// The background as it's drawn. A monochrome widget's own tint or colour gives way to black: glass gets a black
    /// layer over it, still a little see-through, and a solid background goes dark. The widget keeps its own, for
    /// when monochrome is turned off.
    public func drawn(monochrome: Bool) -> WidgetBackground {
        guard monochrome else { return self }
        switch style {
        case .frosted, .glass, .clear: return WidgetBackground(style: style, shade: Self.monochromeShade)
        case .solid: return WidgetBackground(style: .solid, tint: Self.defaultSolidColor)
        case .none: return WidgetBackground(style: .none)
        }
    }

    /// Whether dark text reads better than white: on a light tint that covers most of what's behind it.
    public var prefersDarkContent: Bool {
        guard style != .none, shade < 0.5, let tint else { return false }
        return tint.luminance > 0.6 && tint.opacity >= (style == .solid ? 0.5 : 0.65)
    }
}

/// A colour in sRGB, each part from 0 to 1.
public struct RGBAColor: Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var opacity: Double

    public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
        self.red = Self.clamped(red)
        self.green = Self.clamped(green)
        self.blue = Self.clamped(blue)
        self.opacity = Self.clamped(opacity)
    }

    /// How bright it looks, from 0 for black to 1 for white (relative luminance, WCAG).
    public var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    private static func clamped(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}

extension WidgetBackground.Style: Codable {
    /// A style from a newer Sapphire reads as frosted, rather than making the whole layout unreadable.
    public init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .frosted
    }
}

extension RGBAColor {
    private enum CodingKeys: String, CodingKey {
        case red, green, blue, opacity
    }

    /// Goes through `init`, so values from a file edited by hand stay in range.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(red: try container.decode(Double.self, forKey: .red),
                  green: try container.decode(Double.self, forKey: .green),
                  blue: try container.decode(Double.self, forKey: .blue),
                  opacity: try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1)
    }
}
