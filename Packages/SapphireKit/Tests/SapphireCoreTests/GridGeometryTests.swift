import CoreGraphics
import Testing
@testable import SapphireCore

struct GridGeometryTests {
    /// 4 × 3 cells of 100 with 10 between them: 430 × 320, centered in 1000 × 600.
    private let geometry = GridGeometry(bounds: CGRect(x: 0, y: 0, width: 1000, height: 600),
                                        columns: 4, rows: 3, preferredCellSize: 100, spacing: 10)

    @Test func usesThePreferredSizeWhenItFits() {
        #expect(geometry.cellSize == 100)
        #expect(geometry.frame == CGRect(x: 285, y: 140, width: 430, height: 320))
    }

    @Test func shrinksCellsToFit() {
        let small = GridGeometry(bounds: CGRect(x: 0, y: 0, width: 230, height: 1000),
                                 columns: 4, rows: 3, preferredCellSize: 100, spacing: 10)
        #expect(small.cellSize == 50)
        #expect(small.frame.width == 230)
    }

    @Test func placesCellsAndSpans() {
        #expect(geometry.frame(at: GridPosition(column: 0, row: 0), span: GridSpan(columns: 1, rows: 1))
            == CGRect(x: 285, y: 140, width: 100, height: 100))
        #expect(geometry.frame(at: GridPosition(column: 1, row: 1), span: WidgetSize.large.span)
            == CGRect(x: 395, y: 250, width: 210, height: 210))
    }

    @Test func framesWidgets() {
        let widget = WidgetInstance(kind: "clock", size: .medium, position: GridPosition(column: 2, row: 0))
        #expect(geometry.frame(of: widget) == CGRect(x: 505, y: 140, width: 210, height: 100))
    }

    @Test func snapsToTheNearestCell() {
        let span = GridSpan(columns: 1, rows: 1)
        #expect(geometry.position(nearest: CGPoint(x: 340, y: 140), span: span) == GridPosition(column: 1, row: 0))
        #expect(geometry.position(nearest: CGPoint(x: 330, y: 200), span: span) == GridPosition(column: 0, row: 1))
    }

    @Test func snapsInsideTheGrid() {
        #expect(geometry.position(nearest: CGPoint(x: -500, y: -500), span: WidgetSize.small.span) == GridPosition(column: 0, row: 0))
        #expect(geometry.position(nearest: CGPoint(x: 900, y: 900), span: WidgetSize.wide.span) == GridPosition(column: 0, row: 2))
        #expect(geometry.position(nearest: CGPoint(x: 900, y: 900), span: WidgetSize.large.span) == GridPosition(column: 2, row: 1))
    }

    @Test func findsCellsUnderARect() {
        // Covers the gap between the first two columns of the top row, touching both cells.
        let rect = CGRect(x: 380, y: 150, width: 20, height: 20)
        #expect(geometry.cells(intersecting: rect) == [GridPosition(column: 0, row: 0), GridPosition(column: 1, row: 0)])
        #expect(geometry.cells(intersecting: CGRect(x: 0, y: 0, width: 50, height: 50)).isEmpty)
    }

    @Test func takesItsSizeFromALayout() {
        let fromLayout = GridGeometry(bounds: CGRect(x: 0, y: 0, width: 1000, height: 600),
                                      layout: WidgetGrid(columns: 4, rows: 3), preferredCellSize: 100, spacing: 10)
        #expect(fromLayout == geometry)
    }
}
