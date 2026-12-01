/// A cell in a widget grid. Row 0 is the top row, column 0 the leftmost.
public struct GridPosition: Hashable, Codable, Sendable {
    public var column: Int
    public var row: Int

    public init(column: Int, row: Int) {
        self.column = column
        self.row = row
    }
}

/// How many cells something covers.
public struct GridSpan: Hashable, Codable, Sendable {
    public var columns: Int
    public var rows: Int

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }
}

/// A widget's footprint, in grid cells.
public enum WidgetSize: String, Codable, CaseIterable, Sendable {
    /// 1 × 1
    case small
    /// 2 × 1
    case medium
    /// 2 × 2
    case large
    /// 4 × 1
    case wide

    public var span: GridSpan {
        switch self {
        case .small: GridSpan(columns: 1, rows: 1)
        case .medium: GridSpan(columns: 2, rows: 1)
        case .large: GridSpan(columns: 2, rows: 2)
        case .wide: GridSpan(columns: 4, rows: 1)
        }
    }
}
