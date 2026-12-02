import CoreGraphics
import SapphireCore
import SapphireWidgets

/// The changes Settings and the editor make, so both follow the same rules.
extension LayoutModel {
    func widget(_ id: WidgetInstance.ID, on surface: Surface) -> WidgetInstance? {
        document[surface].widgets.first { $0.id == id }
    }

    /// Adds a widget in the first free spot, at its default size or, if that doesn't fit, a smaller one.
    /// Returns `nil` if there's no room at all.
    @discardableResult
    func addWidget(_ kind: WidgetKind, on surface: Surface) -> WidgetInstance? {
        let blocked = blockedCells(on: surface)
        let sizes = [kind.defaultSize] + kind.sizes.dropFirst().sorted { $0.area < $1.area }
        var added: WidgetInstance?
        update(surface) { layout in
            for size in sizes {
                guard let position = layout.firstFreePosition(for: size, blocked: blocked) else { continue }
                let widget = WidgetInstance(kind: kind.id, size: size, position: position, options: kind.defaultOptions)
                if layout.add(widget, blocked: blocked) {
                    added = widget
                    return true
                }
            }
            return false
        }
        return added
    }

    /// Adds a widget centred as near `point` as the grid allows, `point` being in the main display's points.
    /// Tries the default size first, then smaller ones. Returns `nil` if none fits there.
    @discardableResult
    func addWidget(_ kind: WidgetKind, near point: CGPoint, on surface: Surface) -> WidgetInstance? {
        let (geometry, blocked) = grid(on: surface)
        let sizes = [kind.defaultSize] + kind.sizes.dropFirst().sorted { $0.area < $1.area }
        var added: WidgetInstance?
        update(surface) { layout in
            for size in sizes {
                let frame = geometry.frame(at: GridPosition(column: 0, row: 0), span: size.span)
                let corner = CGPoint(x: point.x - frame.width / 2, y: point.y - frame.height / 2)
                let position = geometry.position(nearest: corner, span: size.span)
                let widget = WidgetInstance(kind: kind.id, size: size, position: position, options: kind.defaultOptions)
                if layout.add(widget, blocked: blocked) {
                    added = widget
                    return true
                }
            }
            return false
        }
        return added
    }

    /// Resizes from the top-left cell, which stays where it is. Returns `false` if the new size doesn't fit there.
    @discardableResult
    func resizeWidget(_ id: WidgetInstance.ID, to size: WidgetSize, on surface: Surface) -> Bool {
        if widget(id, on: surface)?.size == size { return true }
        let blocked = blockedCells(on: surface)
        return update(surface) { $0.resize(id, to: size, blocked: blocked) }
    }

    /// Resizes with the top-left cell at `anchor`, or as near it as the new size fits. Returns `false` if it fits nowhere.
    @discardableResult
    func resizeWidget(_ id: WidgetInstance.ID, to size: WidgetSize, near anchor: GridPosition, on surface: Surface) -> Bool {
        guard let widget = widget(id, on: surface) else { return false }
        if widget.size == size, widget.position == anchor { return true }
        let blocked = blockedCells(on: surface)
        return update(surface) { $0.resize(id, to: size, near: anchor, blocked: blocked) }
    }

    @discardableResult
    func moveWidget(_ id: WidgetInstance.ID, to position: GridPosition, on surface: Surface) -> Bool {
        if widget(id, on: surface)?.position == position { return true }
        let blocked = blockedCells(on: surface)
        return update(surface) { $0.move(id, to: position, blocked: blocked) }
    }

    func removeWidget(_ id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.remove(id)
            return true
        }
    }

    /// `nil` goes back to the widget's default.
    func setPrivacy(_ privacy: PrivacyLevel?, for id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.setPrivacy(privacy, for: id)
            return true
        }
    }

    /// Picks a layout for the widget's current size.
    func setVariant(_ variant: String, for id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.setVariant(variant, for: id)
            return true
        }
    }

    /// `nil` goes back to the standard background.
    func setBackground(_ background: WidgetBackground?, for id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.setBackground(background == .standard ? nil : background, for: id)
            return true
        }
    }

    /// A widget's options as its own type, or the defaults if they don't decode.
    static func options<Widget: SapphireWidget>(of widget: WidgetInstance, as type: Widget.Type) -> Widget.Options {
        (try? widget.options.decode(Widget.Options.self)) ?? Widget.defaultOptions
    }

    /// Changes one of a widget's options, keeping the rest.
    func updateOptions<Widget: SapphireWidget>(of id: WidgetInstance.ID, as type: Widget.Type, on surface: Surface,
                                               _ change: (inout Widget.Options) -> Void) {
        guard let widget = widget(id, on: surface) else { return }
        var options = Self.options(of: widget, as: type)
        change(&options)
        guard let encoded = try? JSONValue(encoding: options) else { return }
        update(surface) { layout in
            layout.setOptions(encoded, for: id)
            return true
        }
    }

    /// Whether a Now Playing widget shows lyrics: they're turned on, and its size and layout have room for them.
    static func showsLyrics(_ widget: WidgetInstance) -> Bool {
        hasRoomForLyrics(widget) && options(of: widget, as: NowPlayingWidget.self).showsLyrics
    }

    static func hasRoomForLyrics(_ widget: WidgetInstance) -> Bool {
        guard widget.kind == NowPlayingWidget.kind, let kind = WidgetCatalog.kind(widget.kind) else { return false }
        return NowPlayingWidget.hasRoomForLyrics(size: widget.size, variant: kind.variant(of: widget))
    }

    func setShowsLyrics(_ shows: Bool, for id: WidgetInstance.ID, on surface: Surface) {
        updateOptions(of: id, as: NowPlayingWidget.self, on: surface) { $0.showsLyrics = shows }
    }
}

extension WidgetSize {
    var area: Int { span.columns * span.rows }

    var displayName: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .wide: "Wide"
        }
    }
}
