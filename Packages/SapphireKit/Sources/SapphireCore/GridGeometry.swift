import CoreGraphics

/// Where a grid's cells are on screen. Coordinates have their origin at the top left, as in SwiftUI.
///
/// Cells are square. They use `preferredCellSize` when the grid fits, and shrink to fit when it doesn't.
/// The grid is centered in `bounds`.
public struct GridGeometry: Hashable, Sendable {
    public let columns: Int
    public let rows: Int
    public let cellSize: CGFloat
    public let spacing: CGFloat
    /// The top-left corner of the top-left cell.
    public let origin: CGPoint

    public init(bounds: CGRect, columns: Int, rows: Int, preferredCellSize: CGFloat, spacing: CGFloat) {
        self.columns = max(1, columns)
        self.rows = max(1, rows)
        self.spacing = spacing
        let fitWidth = (bounds.width - CGFloat(self.columns - 1) * spacing) / CGFloat(self.columns)
        let fitHeight = (bounds.height - CGFloat(self.rows - 1) * spacing) / CGFloat(self.rows)
        cellSize = max(0, min(preferredCellSize, fitWidth, fitHeight))
        origin = CGPoint(x: bounds.midX - Self.length(self.columns, cellSize, spacing) / 2,
                         y: bounds.midY - Self.length(self.rows, cellSize, spacing) / 2)
    }

    public init(bounds: CGRect, layout: WidgetGrid, preferredCellSize: CGFloat, spacing: CGFloat) {
        self.init(bounds: bounds, columns: layout.columns, rows: layout.rows, preferredCellSize: preferredCellSize, spacing: spacing)
    }

    /// The whole grid.
    public var frame: CGRect {
        CGRect(origin: origin, size: CGSize(width: Self.length(columns, cellSize, spacing),
                                            height: Self.length(rows, cellSize, spacing)))
    }

    public func frame(at position: GridPosition, span: GridSpan) -> CGRect {
        CGRect(x: origin.x + CGFloat(position.column) * (cellSize + spacing),
               y: origin.y + CGFloat(position.row) * (cellSize + spacing),
               width: Self.length(span.columns, cellSize, spacing),
               height: Self.length(span.rows, cellSize, spacing))
    }

    public func frame(of widget: WidgetInstance) -> CGRect {
        frame(at: widget.position, span: widget.size.span)
    }

    /// The cell to snap to when something of `span` is dropped with its top-left corner at `point`.
    /// Always a position where the span stays inside the grid.
    public func position(nearest point: CGPoint, span: GridSpan) -> GridPosition {
        let step = cellSize + spacing
        guard step > 0 else { return GridPosition(column: 0, row: 0) }
        let column = Int(((point.x - origin.x) / step).rounded())
        let row = Int(((point.y - origin.y) / step).rounded())
        return GridPosition(column: min(max(column, 0), max(columns - span.columns, 0)),
                            row: min(max(row, 0), max(rows - span.rows, 0)))
    }

    /// The cells that overlap `rect`, such as the system clock or the password field, which widgets must not cover.
    public func cells(intersecting rect: CGRect) -> Set<GridPosition> {
        var cells = Set<GridPosition>()
        for row in 0..<rows {
            for column in 0..<columns {
                let position = GridPosition(column: column, row: row)
                if frame(at: position, span: GridSpan(columns: 1, rows: 1)).intersects(rect) { cells.insert(position) }
            }
        }
        return cells
    }

    private static func length(_ count: Int, _ cellSize: CGFloat, _ spacing: CGFloat) -> CGFloat {
        CGFloat(count) * cellSize + CGFloat(max(count - 1, 0)) * spacing
    }
}
