import Foundation

/// The look the widgets on a surface share: what they sit on, their corners and shadow, and their text. A widget can
/// have its own of each, which goes before the theme's (see `appearance(of:)`).
public struct Theme: Hashable, Sendable {
    public var background: WidgetBackground
    /// How round the cards' corners are, in points.
    public var cornerRadius: Double {
        didSet { cornerRadius = Self.clampedCornerRadius(cornerRadius) }
    }
    /// Whether the cards cast a soft shadow on what's behind them. Neutral glass always does.
    public var hasShadow: Bool
    public var font: WidgetFont
    public var isMonochrome: Bool
    /// While monochrome, album covers stay in colour, and only the rest goes black and white.
    public var keepsArtworkInColor: Bool

    public init(background: WidgetBackground = .standard, cornerRadius: Double = Theme.standardCornerRadius,
                hasShadow: Bool = false, font: WidgetFont = .standard, isMonochrome: Bool = false,
                keepsArtworkInColor: Bool = false) {
        self.background = background
        self.cornerRadius = Self.clampedCornerRadius(cornerRadius)
        self.hasShadow = hasShadow
        self.font = font
        self.isMonochrome = isMonochrome
        self.keepsArtworkInColor = keepsArtworkInColor
    }

    public static let standard = Theme()
    public static let standardCornerRadius: Double = 24
    /// Up to round ends on a small widget's buttons, short of turning the card into a circle.
    public static let cornerRadiusRange: ClosedRange<Double> = 0...44

    /// Within `cornerRadiusRange`, for a theme's corners or a widget's own.
    public static func clampedCornerRadius(_ radius: Double) -> Double {
        radius.isFinite ? min(max(radius, cornerRadiusRange.lowerBound), cornerRadiusRange.upperBound) : standardCornerRadius
    }

    /// The same look in another font. Picking a theme keeps the font the user chose.
    public func withFont(_ font: WidgetFont) -> Theme {
        var theme = self
        theme.font = font
        return theme
    }

    /// How `widget` is drawn: with its own background, corners, shadow, font and monochrome where it has them, and
    /// the theme's otherwise. A widget that is monochrome on its own keeps its covers as the theme says, unless it
    /// says otherwise too.
    public func appearance(of widget: WidgetInstance) -> WidgetAppearance {
        let isMonochrome = widget.isMonochrome ?? self.isMonochrome
        let background = (widget.background ?? background).drawn(monochrome: isMonochrome)
        return WidgetAppearance(
            background: background,
            font: widget.font ?? font,
            isMonochrome: isMonochrome,
            keepsArtworkInColor: widget.keepsArtworkInColor ?? keepsArtworkInColor,
            cornerRadius: widget.cornerRadius ?? cornerRadius,
            castsShadow: background.style != .none && ((widget.hasShadow ?? hasShadow) || background.isNeutralGlass))
    }
}

/// How one widget is drawn: its surface's theme, with whatever the widget sets for itself.
public struct WidgetAppearance: Hashable, Sendable {
    /// As drawn: neutral glass for a monochrome widget (see `WidgetBackground.drawn(monochrome:)`).
    public var background: WidgetBackground
    public var font: WidgetFont
    public var isMonochrome: Bool
    /// While monochrome, whether album covers stay in colour. Only widgets that show one take it.
    public var keepsArtworkInColor: Bool
    public var cornerRadius: Double
    /// Whether the card casts a shadow. One with no background never does: its content has a shadow of its own.
    public var castsShadow: Bool
}

extension Theme: Codable {
    private enum CodingKeys: String, CodingKey {
        case background, cornerRadius, font
        case hasShadow = "shadow"
        case isMonochrome = "monochrome"
        case keepsArtworkInColor = "artworkInColor"
    }

    /// Anything missing takes the standard theme's value, and a font from a newer Sapphire is drawn as the
    /// standard one, so a theme file always loads.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            background: try container.decodeIfPresent(WidgetBackground.self, forKey: .background) ?? .standard,
            cornerRadius: try container.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? Self.standardCornerRadius,
            hasShadow: try container.decodeIfPresent(Bool.self, forKey: .hasShadow) ?? false,
            font: (try? container.decodeIfPresent(String.self, forKey: .font)).flatMap { $0.flatMap(WidgetFont.init(rawValue:)) } ?? .standard,
            isMonochrome: try container.decodeIfPresent(Bool.self, forKey: .isMonochrome) ?? false,
            keepsArtworkInColor: try container.decodeIfPresent(Bool.self, forKey: .keepsArtworkInColor) ?? false)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(background, forKey: .background)
        try container.encode(cornerRadius, forKey: .cornerRadius)
        try container.encode(hasShadow, forKey: .hasShadow)
        try container.encode(font.rawValue, forKey: .font)
        try container.encode(isMonochrome, forKey: .isMonochrome)
        try container.encode(keepsArtworkInColor, forKey: .keepsArtworkInColor)
    }
}

/// A theme with a name: one Sapphire comes with, or one saved as a `.sapphiretheme` file (see `ThemeStore`).
public struct NamedTheme: Hashable, Identifiable, Sendable {
    public var name: String
    public var theme: Theme
    /// Where it's saved. `nil` for the themes Sapphire comes with.
    public var fileURL: URL?

    public init(name: String, theme: Theme, fileURL: URL? = nil) {
        self.name = name
        self.theme = theme
        self.fileURL = fileURL
    }

    public var id: String { fileURL?.path(percentEncoded: false) ?? "built-in:\(name)" }
}

extension NamedTheme {
    /// The themes Sapphire comes with, the standard one first. They leave the font alone, which picking a theme keeps.
    public static let builtIn: [NamedTheme] = [
        NamedTheme(name: "Frosted", theme: .standard),
        NamedTheme(name: "Glass", theme: Theme(background: WidgetBackground(style: .glass), cornerRadius: 28)),
        NamedTheme(name: "Clear", theme: Theme(background: WidgetBackground(style: .clear), cornerRadius: 28)),
        NamedTheme(name: "Midnight", theme: Theme(
            background: WidgetBackground(style: .frosted, tint: RGBAColor(red: 0.04, green: 0.11, blue: 0.23, opacity: 0.55)))),
        NamedTheme(name: "Wallpaper", theme: Theme(
            background: WidgetBackground(style: .frosted, tint: RGBAColor(red: 0.25, green: 0.45, blue: 1, opacity: 0.5), tintSource: .wallpaper),
            cornerRadius: 28)),
        NamedTheme(name: "Album", theme: Theme(
            background: WidgetBackground(style: .glass, tint: RGBAColor(red: 0.25, green: 0.45, blue: 1, opacity: 0.55), tintSource: .artwork),
            cornerRadius: 28)),
        NamedTheme(name: "Monochrome", theme: Theme(cornerRadius: 22, isMonochrome: true)),
        NamedTheme(name: "Paper", theme: Theme(
            background: WidgetBackground(style: .solid, tint: RGBAColor(red: 0.96, green: 0.94, blue: 0.9, opacity: 0.94)),
            cornerRadius: 16, hasShadow: true)),
        NamedTheme(name: "Ink", theme: Theme(
            background: WidgetBackground(style: .solid, tint: RGBAColor(red: 0.02, green: 0.03, blue: 0.03, opacity: 0.85)),
            cornerRadius: 8)),
        NamedTheme(name: "Bare", theme: Theme(background: WidgetBackground(style: .none))),
    ]
}
