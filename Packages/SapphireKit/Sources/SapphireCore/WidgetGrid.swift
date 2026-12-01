/// Widgets on a grid of cells. Every change keeps the rules: widgets stay inside the grid, never overlap,
/// and never cover a blocked cell, such as one under the lock screen's clock or password field.
///
/// Blocked cells come from the screen the grid is shown on (see `GridGeometry.cells(intersecting:)`), so they're
/// passed in rather than stored.
public struct WidgetGrid: Hashable, Codable, Sendable {
    public private(set) var columns: Int
    public private(set) var rows: Int
    public private(set) var widgets: [WidgetInstance]

    public init(columns: Int, rows: Int, widgets: [WidgetInstance] = []) {
        self.columns = max(1, columns)
        self.rows = max(1, rows)
        self.widgets = []
        for widget in widgets { add(widget) }
    }

    /// Whether a widget of `size` fits at `position`. `ignoring` leaves a widget out of the overlap check,
    /// so it can be tested against its own new place.
    public func canPlace(
        _ size: WidgetSize,
        at position: GridPosition,
        blocked: Set<GridPosition> = [],
        ignoring id: WidgetInstance.ID? = nil
    ) -> Bool {
        let span = size.span
        guard position.column >= 0, position.row >= 0,
              position.column + span.columns <= columns, position.row + span.rows <= rows
        else { return false }
        let taken = Set(widgets.filter { $0.id != id }.flatMap(\.cells)).union(blocked)
        return taken.isDisjoint(with: WidgetInstance.cells(at: position, span: span))
    }

    /// The first place `size` fits, going row by row from the top left. `ignoring` treats a widget's cells as free,
    /// for finding it a new place.
    public func firstFreePosition(
        for size: WidgetSize,
        blocked: Set<GridPosition> = [],
        ignoring id: WidgetInstance.ID? = nil
    ) -> GridPosition? {
        for row in 0..<rows {
            for column in 0..<columns {
                let position = GridPosition(column: column, row: row)
                if canPlace(size, at: position, blocked: blocked, ignoring: id) { return position }
            }
        }
        return nil
    }

    /// Adds the widget at its own position. Returns `false`, and changes nothing, if it doesn't fit there.
    @discardableResult
    public mutating func add(_ widget: WidgetInstance, blocked: Set<GridPosition> = []) -> Bool {
        guard !widgets.contains(where: { $0.id == widget.id }),
              canPlace(widget.size, at: widget.position, blocked: blocked)
        else { return false }
        widgets.append(widget)
        return true
    }

    @discardableResult
    public mutating func move(_ id: WidgetInstance.ID, to position: GridPosition, blocked: Set<GridPosition> = []) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }),
              canPlace(widgets[index].size, at: position, blocked: blocked, ignoring: id)
        else { return false }
        widgets[index].position = position
        return true
    }

    /// Resizes from the top-left cell, which stays where it is.
    @discardableResult
    public mutating func resize(_ id: WidgetInstance.ID, to size: WidgetSize, blocked: Set<GridPosition> = []) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }),
              canPlace(size, at: widgets[index].position, blocked: blocked, ignoring: id)
        else { return false }
        widgets[index].size = size
        return true
    }

    /// Resizes a widget where it is if it fits there, or moves it to the first place it fits. Returns `false`,
    /// and changes nothing, if it fits nowhere.
    @discardableResult
    public mutating func resizeOrMove(_ id: WidgetInstance.ID, to size: WidgetSize, blocked: Set<GridPosition> = []) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return false }
        if canPlace(size, at: widgets[index].position, blocked: blocked, ignoring: id) {
            widgets[index].size = size
            return true
        }
        guard let position = firstFreePosition(for: size, blocked: blocked, ignoring: id) else { return false }
        widgets[index].size = size
        widgets[index].position = position
        return true
    }

    public mutating func setOptions(_ options: JSONValue, for id: WidgetInstance.ID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].options = options
    }

    /// `nil` goes back to the widget's default.
    public mutating func setPrivacy(_ privacy: PrivacyLevel?, for id: WidgetInstance.ID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].privacy = privacy
    }

    public mutating func remove(_ id: WidgetInstance.ID) {
        widgets.removeAll { $0.id == id }
    }

    /// The same layout with only the widgets that still fit, in order. For a file edited by hand or written by a
    /// buggy build, or for a screen whose blocked cells have changed.
    public func normalized(blocked: Set<GridPosition> = []) -> WidgetGrid {
        var layout = WidgetGrid(columns: columns, rows: rows)
        for widget in widgets { layout.add(widget, blocked: blocked) }
        return layout
    }
}

extension WidgetGrid {
    private enum CodingKeys: String, CodingKey {
        case columns, rows, widgets
    }

    /// Reads whatever the file holds, without dropping anything. Call `normalized(blocked:)` before showing it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        columns = max(1, try container.decode(Int.self, forKey: .columns))
        rows = max(1, try container.decode(Int.self, forKey: .rows))
        widgets = try container.decode([WidgetInstance].self, forKey: .widgets)
    }
}
