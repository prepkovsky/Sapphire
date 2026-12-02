import Foundation

/// One widget placed in a layout.
public struct WidgetInstance: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    /// Which widget this is, such as `"nowPlaying"` or `"clock"`.
    public var kind: String
    public var size: WidgetSize
    /// The top-left cell it covers.
    public var position: GridPosition
    /// The widget's own options, which it decodes into its options type.
    public var options: JSONValue
    /// `nil` uses the widget's default for the lock screen.
    public var privacy: PrivacyLevel?
    /// The layout picked for each size, by the widget's own name for it. A size without one uses the widget's
    /// first layout for that size, so each size keeps its own choice.
    public var variants: [WidgetSize: String]
    /// `nil` uses the standard background.
    public var background: WidgetBackground?

    public init(
        id: UUID = UUID(),
        kind: String,
        size: WidgetSize,
        position: GridPosition,
        options: JSONValue = .emptyObject,
        privacy: PrivacyLevel? = nil,
        variants: [WidgetSize: String] = [:],
        background: WidgetBackground? = nil
    ) {
        self.id = id
        self.kind = kind
        self.size = size
        self.position = position
        self.options = options
        self.privacy = privacy
        self.variants = variants
        self.background = background
    }

    /// Every cell the widget covers.
    public var cells: [GridPosition] {
        Self.cells(at: position, span: size.span)
    }

    static func cells(at position: GridPosition, span: GridSpan) -> [GridPosition] {
        (position.row..<position.row + span.rows).flatMap { row in
            (position.column..<position.column + span.columns).map { GridPosition(column: $0, row: row) }
        }
    }
}

extension WidgetInstance {
    private enum CodingKeys: String, CodingKey {
        case id, kind, size, position, options, privacy, variants, background
    }

    /// Settings added since the first version may be missing, and take their defaults.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(String.self, forKey: .kind)
        size = try container.decode(WidgetSize.self, forKey: .size)
        position = try container.decode(GridPosition.self, forKey: .position)
        options = try container.decodeIfPresent(JSONValue.self, forKey: .options) ?? .emptyObject
        privacy = try container.decodeIfPresent(PrivacyLevel.self, forKey: .privacy)
        // Sizes this version doesn't know are dropped rather than failing the whole file.
        let variants = try container.decodeIfPresent([String: String].self, forKey: .variants) ?? [:]
        self.variants = Dictionary(uniqueKeysWithValues: variants.compactMap { key, value in
            WidgetSize(rawValue: key).map { ($0, value) }
        })
        background = try container.decodeIfPresent(WidgetBackground.self, forKey: .background)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(size, forKey: .size)
        try container.encode(position, forKey: .position)
        try container.encode(options, forKey: .options)
        try container.encodeIfPresent(privacy, forKey: .privacy)
        if !variants.isEmpty {
            try container.encode(Dictionary(uniqueKeysWithValues: variants.map { ($0.key.rawValue, $0.value) }), forKey: .variants)
        }
        try container.encodeIfPresent(background, forKey: .background)
    }
}
