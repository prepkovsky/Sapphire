import CoreGraphics
import Foundation

/// Version 1 of `layouts.json`, which placed widgets on a grid of cells centred on the screen. Only read, to
/// convert it.
struct GridLayoutDocument: Decodable {
    var lockScreen: Grid
    var desktop: Grid

    struct Grid: Decodable {
        var columns: Int
        var rows: Int
        var widgets: [Widget]
    }

    struct Widget: Decodable {
        var id: UUID
        var kind: String
        var size: WidgetSize
        var position: Cell
        var options: JSONValue?
        var privacy: PrivacyLevel?
        var variants: [String: String]?
        var background: WidgetBackground?
    }

    struct Cell: Decodable {
        var column: Int
        var row: Int
    }

    /// Each widget centred where it used to be on a screen of `screenSize`.
    func converted(screenSize: CGSize) -> LayoutDocument {
        LayoutDocument(lockScreen: lockScreen.converted(screenSize: screenSize),
                       desktop: desktop.converted(screenSize: screenSize))
    }
}

extension GridLayoutDocument.Grid {
    func converted(screenSize: CGSize) -> SurfaceLayout {
        let space = LayoutSpace(size: screenSize)
        let columns = max(1, self.columns), rows = max(1, self.rows)
        let spacing = SurfaceMetrics.spacing
        // How version 1 laid the grid out: square cells, shrunk if the grid didn't fit, centred on the screen.
        let cell = max(0, min(SurfaceMetrics.unit,
                              (screenSize.width - CGFloat(columns - 1) * spacing) / CGFloat(columns),
                              (screenSize.height - CGFloat(rows - 1) * spacing) / CGFloat(rows)))
        let step = cell + spacing
        let origin = CGPoint(x: (screenSize.width - (CGFloat(columns) * step - spacing)) / 2,
                             y: (screenSize.height - (CGFloat(rows) * step - spacing)) / 2)
        return SurfaceLayout(widgets: widgets.map { old in
            let points = old.size.points
            let corner = CGPoint(x: origin.x + CGFloat(old.position.column) * step, y: origin.y + CGFloat(old.position.row) * step)
            return WidgetInstance(
                id: old.id, kind: old.kind, size: old.size,
                center: space.center(of: CGRect(origin: corner, size: points)),
                options: old.options ?? .emptyObject, privacy: old.privacy,
                variants: Dictionary(uniqueKeysWithValues: (old.variants ?? [:]).compactMap { key, value in
                    WidgetSize(rawValue: key).map { ($0, value) }
                }),
                background: old.background)
        })
    }
}
