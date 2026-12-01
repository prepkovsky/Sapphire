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

    public init(
        id: UUID = UUID(),
        kind: String,
        size: WidgetSize,
        position: GridPosition,
        options: JSONValue = .emptyObject,
        privacy: PrivacyLevel? = nil
    ) {
        self.id = id
        self.kind = kind
        self.size = size
        self.position = position
        self.options = options
        self.privacy = privacy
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
