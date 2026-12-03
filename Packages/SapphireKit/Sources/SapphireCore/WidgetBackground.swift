import Foundation

/// What a widget's content sits on.
public struct WidgetBackground: Hashable, Sendable {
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

    /// Where a tint's colour comes from. Its opacity, how strong it is, is always the tint's own.
    public enum TintSource: String, CaseIterable, Sendable {
        /// The colour that was picked.
        case custom
        /// The main display's wallpaper.
        case wallpaper
        /// The cover of what's playing, changing with each song; the wallpaper's while there's none.
        case artwork
    }

    public var style: Style
    /// Laid over the background, or the colour of a solid one. Its opacity is how strong it is.
    public var tint: RGBAColor?
    public var tintSource: TintSource
    /// Drawn as neutral glass whatever the style: a light blur under a soft white sheen, a thin white edge and a
    /// drop shadow. Only for drawing a monochrome widget (see `drawn(monochrome:)`); never saved.
    public var isNeutralGlass = false

    public init(style: Style = .frosted, tint: RGBAColor? = nil, tintSource: TintSource = .custom, isNeutralGlass: Bool = false) {
        self.style = style
        self.tint = tint
        self.tintSource = tintSource
        self.isNeutralGlass = isNeutralGlass
    }

    public static let standard = WidgetBackground()

    /// A solid background without a tint of its own.
    public static let defaultSolidColor = RGBAColor(red: 0.11, green: 0.11, blue: 0.12, opacity: 0.92)
    /// What a tint starts as when it's turned on: a soft blue.
    public static let starterTint = RGBAColor(red: 0.25, green: 0.45, blue: 1, opacity: 0.35)

    /// Whether the background has a colour to take from the wallpaper or the artwork: a tint, or a solid colour.
    public var hasColor: Bool {
        style == .solid || (style != .none && tint != nil)
    }

    /// The background with the colour its tint comes from, given the colours found in the wallpaper and the
    /// artwork; it keeps its opacity. One with nothing found yet keeps the colour that was picked.
    public func withTintColor(wallpaper: RGBAColor?, artwork: RGBAColor?) -> WidgetBackground {
        let found: RGBAColor? = switch tintSource {
        case .custom: nil
        case .wallpaper: wallpaper
        case .artwork: artwork ?? wallpaper
        }
        guard let found, hasColor else { return self }
        var background = self
        let opacity = (tint ?? Self.defaultSolidColor).opacity
        background.tint = RGBAColor(red: found.red, green: found.green, blue: found.blue, opacity: opacity)
        background.tintSource = .custom
        return background
    }

    /// The background as it's drawn. A monochrome widget has neutral glass instead of its own style and tint,
    /// unless it has no background at all. The widget keeps its own, for when monochrome is turned off.
    public func drawn(monochrome: Bool) -> WidgetBackground {
        guard monochrome, style != .none else { return self }
        return WidgetBackground(style: style, isNeutralGlass: true)
    }

    /// Whether dark text reads better than white: on a light tint that covers most of what's behind it.
    public var prefersDarkContent: Bool {
        guard style != .none, !isNeutralGlass, let tint else { return false }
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

extension WidgetBackground: Codable {
    private enum CodingKeys: String, CodingKey {
        case style, tint
        case tintSource = "tintFrom"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        style = try container.decodeIfPresent(Style.self, forKey: .style) ?? .frosted
        tint = try container.decodeIfPresent(RGBAColor.self, forKey: .tint)
        // A source from a newer Sapphire keeps the colour that was picked.
        tintSource = (try? container.decodeIfPresent(String.self, forKey: .tintSource)).flatMap { $0.flatMap(TintSource.init(rawValue:)) } ?? .custom
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(style, forKey: .style)
        try container.encodeIfPresent(tint, forKey: .tint)
        if tintSource != .custom { try container.encode(tintSource.rawValue, forKey: .tintSource) }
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
