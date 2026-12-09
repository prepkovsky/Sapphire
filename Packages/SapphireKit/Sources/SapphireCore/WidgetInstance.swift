import Foundation

/// One widget placed in a layout.
public struct WidgetInstance: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    /// Which widget this is, such as `"nowPlaying"` or `"clock"`.
    public var kind: String
    public var size: WidgetSize
    /// Where its centre is on the screen.
    public var center: RelativePoint
    /// The widget's own options, which it decodes into its options type.
    public var options: JSONValue
    /// `nil` uses the widget's default for the lock screen.
    public var privacy: PrivacyLevel?
    /// The layout picked for each size, by the widget's own name for it. A size without one uses the widget's
    /// first layout for that size, so each size keeps its own choice.
    public var variants: [WidgetSize: String]
    /// The widget's own background, corners, shadow, font and monochrome. `nil` takes the surface's theme's (see
    /// `Theme.appearance(of:)`).
    public var background: WidgetBackground?
    /// In points, within `Theme.cornerRadiusRange`.
    public var cornerRadius: Double? {
        didSet { cornerRadius = cornerRadius.map(Theme.clampedCornerRadius) }
    }
    public var hasShadow: Bool?
    public var font: WidgetFont?
    /// Black and white: artwork goes grey and coloured accents take the text's colour. The background keeps its own.
    public var isMonochrome: Bool?
    /// While monochrome, whether the album cover stays in colour.
    public var keepsArtworkInColor: Bool?

    public init(
        id: UUID = UUID(),
        kind: String,
        size: WidgetSize,
        center: RelativePoint,
        options: JSONValue = .emptyObject,
        privacy: PrivacyLevel? = nil,
        variants: [WidgetSize: String] = [:],
        background: WidgetBackground? = nil,
        cornerRadius: Double? = nil,
        hasShadow: Bool? = nil,
        isMonochrome: Bool? = nil,
        keepsArtworkInColor: Bool? = nil,
        font: WidgetFont? = nil
    ) {
        self.id = id
        self.kind = kind
        self.size = size
        self.center = center
        self.options = options
        self.privacy = privacy
        self.variants = variants
        self.background = background
        self.cornerRadius = cornerRadius.map(Theme.clampedCornerRadius)
        self.hasShadow = hasShadow
        self.isMonochrome = isMonochrome
        self.keepsArtworkInColor = keepsArtworkInColor
        self.font = font
    }
}

/// The typeface a widget's text is set in, all of it San Francisco in one of its designs.
public enum WidgetFont: String, CaseIterable, Sendable {
    /// Each widget's own mix, such as rounded figures beside plain text.
    case standard
    case rounded
    case serif
    case monospaced
}

extension WidgetInstance {
    /// Whether the widget has a background, corners, shadow, font or monochrome of its own rather than its theme's.
    public var hasOwnAppearance: Bool {
        background != nil || cornerRadius != nil || hasShadow != nil || font != nil || isMonochrome != nil
            || keepsArtworkInColor != nil
    }

    /// The same widget somewhere else, for comparing two widgets apart from where they are.
    public func withCenter(_ center: RelativePoint) -> WidgetInstance {
        var widget = self
        widget.center = center
        return widget
    }
}

extension RelativePoint {
    public static let zero = RelativePoint(x: 0, y: 0)
}

extension WidgetInstance {
    private enum CodingKeys: String, CodingKey {
        case id, kind, size, center, options, privacy, variants, background, cornerRadius, font
        case hasShadow = "shadow"
        case isMonochrome = "monochrome"
        case keepsArtworkInColor = "artworkInColor"
    }

    /// Settings added since the first version may be missing, and take their defaults.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(String.self, forKey: .kind)
        size = try container.decode(WidgetSize.self, forKey: .size)
        center = try container.decode(RelativePoint.self, forKey: .center)
        options = try container.decodeIfPresent(JSONValue.self, forKey: .options) ?? .emptyObject
        privacy = try container.decodeIfPresent(PrivacyLevel.self, forKey: .privacy)
        // Sizes this version doesn't know are dropped rather than failing the whole file.
        let variants = try container.decodeIfPresent([String: String].self, forKey: .variants) ?? [:]
        self.variants = Dictionary(uniqueKeysWithValues: variants.compactMap { key, value in
            WidgetSize(rawValue: key).map { ($0, value) }
        })
        background = try container.decodeIfPresent(WidgetBackground.self, forKey: .background)
        cornerRadius = try container.decodeIfPresent(Double.self, forKey: .cornerRadius).map(Theme.clampedCornerRadius)
        hasShadow = try container.decodeIfPresent(Bool.self, forKey: .hasShadow)
        isMonochrome = try container.decodeIfPresent(Bool.self, forKey: .isMonochrome)
        keepsArtworkInColor = try container.decodeIfPresent(Bool.self, forKey: .keepsArtworkInColor)
        // A font this version doesn't know is drawn as the theme's, rather than failing the whole file.
        font = (try? container.decodeIfPresent(String.self, forKey: .font)).flatMap { $0.flatMap(WidgetFont.init(rawValue:)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(size, forKey: .size)
        try container.encode(center, forKey: .center)
        try container.encode(options, forKey: .options)
        try container.encodeIfPresent(privacy, forKey: .privacy)
        if !variants.isEmpty {
            try container.encode(Dictionary(uniqueKeysWithValues: variants.map { ($0.key.rawValue, $0.value) }), forKey: .variants)
        }
        try container.encodeIfPresent(background, forKey: .background)
        try container.encodeIfPresent(cornerRadius, forKey: .cornerRadius)
        try container.encodeIfPresent(hasShadow, forKey: .hasShadow)
        try container.encodeIfPresent(isMonochrome, forKey: .isMonochrome)
        try container.encodeIfPresent(keepsArtworkInColor, forKey: .keepsArtworkInColor)
        try container.encodeIfPresent(font?.rawValue, forKey: .font)
    }
}
