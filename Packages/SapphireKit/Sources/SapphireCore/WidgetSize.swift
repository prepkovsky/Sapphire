import CoreGraphics

/// How many units of `SurfaceMetrics.unit` something covers, across and down.
public struct GridSpan: Hashable, Codable, Sendable {
    public var columns: Int
    public var rows: Int

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }
}

/// A widget's size. Sizes are whole numbers of units with a gap between them, so two small widgets side by side
/// line up with a medium one.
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

    /// In points. A medium widget is 368 × 176 pt.
    public var points: CGSize {
        CGSize(width: Self.length(span.columns), height: Self.length(span.rows))
    }

    private static func length(_ units: Int) -> CGFloat {
        CGFloat(units) * SurfaceMetrics.unit + CGFloat(max(units - 1, 0)) * SurfaceMetrics.spacing
    }
}
