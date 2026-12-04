import CoreGraphics
import SapphireCore
import SapphireWidgets

/// The changes Settings and the editor make, so both follow the same rules.
extension LayoutModel {
    func widget(_ id: WidgetInstance.ID, on surface: Surface) -> WidgetInstance? {
        document[surface].widgets.first { $0.id == id }
    }

    /// Adds a widget in the first free spot from the top left, at its default size or, if that doesn't fit, a
    /// smaller one. Returns `nil` if there's no room at all.
    @discardableResult
    func addWidget(_ kind: WidgetKind, on surface: Surface) -> WidgetInstance? {
        let space = space(on: surface)
        return add(kind, on: surface) { layout, size in layout.firstFreeCenter(for: size, in: space) }
    }

    /// Adds a widget centred as near `point` as it fits, `point` being in the main display's points. Tries the
    /// default size first, then smaller ones. Returns `nil` if none fits anywhere near.
    @discardableResult
    func addWidget(_ kind: WidgetKind, near point: CGPoint, on surface: Surface) -> WidgetInstance? {
        let space = space(on: surface)
        return add(kind, on: surface) { layout, size in
            let points = size.points
            let wanted = space.center(of: CGRect(x: point.x - points.width / 2, y: point.y - points.height / 2,
                                                 width: points.width, height: points.height))
            return layout.nearestFreeCenter(for: size, near: wanted, in: space, within: Self.dropReach)
        }
    }

    /// How far, in points, a widget dropped where it doesn't fit may be moved to the nearest place it does.
    static let dropReach: CGFloat = 160

    private func add(_ kind: WidgetKind, on surface: Surface,
                     place: (SurfaceLayout, WidgetSize) -> RelativePoint?) -> WidgetInstance? {
        guard kind.allows(surface) else { return nil }
        let space = space(on: surface)
        let sizes = [kind.defaultSize] + kind.sizes.dropFirst().sorted { $0.area < $1.area }
        var added: WidgetInstance?
        update(surface) { layout in
            for size in sizes {
                guard let center = place(layout, size) else { continue }
                let widget = WidgetInstance(kind: kind.id, size: size, center: center, options: kind.defaultOptions)
                if layout.add(widget, in: space) {
                    added = widget
                    return true
                }
            }
            return false
        }
        return added
    }

    /// Resizes with the top-left corner where it is. Returns `false` if the new size doesn't fit there.
    @discardableResult
    func resizeWidget(_ id: WidgetInstance.ID, to size: WidgetSize, on surface: Surface) -> Bool {
        if widget(id, on: surface)?.size == size { return true }
        let space = space(on: surface)
        return update(surface) { $0.resize(id, to: size, in: space) }
    }

    /// Resizes with the top-left corner at `corner`, in the main display's points, or as near it as the new size
    /// fits. Returns `false` if it fits nowhere.
    @discardableResult
    func resizeWidget(_ id: WidgetInstance.ID, to size: WidgetSize, corner: CGPoint, on surface: Surface) -> Bool {
        let space = space(on: surface)
        return update(surface) { $0.resize(id, to: size, corner: corner, in: space) }
    }

    /// Moves a widget so its centre is at `center`, or as near it as it fits within `reach` points. Returns
    /// `false` if it fits nowhere that close. `space` is the screen it was moved on, the main display unless given.
    @discardableResult
    func moveWidget(_ id: WidgetInstance.ID, to center: RelativePoint, on surface: Surface, in space: LayoutSpace? = nil,
                    reach: CGFloat = 0) -> Bool {
        guard let widget = widget(id, on: surface) else { return false }
        if widget.center == center { return true }
        let space = space ?? self.space(on: surface)
        return update(surface) { layout in
            guard let place = layout.nearestFreeCenter(for: widget.size, near: center, in: space, ignoring: id, within: reach)
            else { return false }
            return layout.move(id, to: place, in: space)
        }
    }

    /// Moves a widget by up to `offset` points from where the main display shows it, stopping against whatever's in
    /// the way. Returns `false` if it can't move that way at all.
    @discardableResult
    func nudgeWidget(_ id: WidgetInstance.ID, by offset: CGSize, on surface: Surface) -> Bool {
        var layout = shown(on: surface)
        guard layout.nudge(id, by: offset, in: space(on: surface)),
              let center = layout.widgets.first(where: { $0.id == id })?.center
        else { return false }
        return moveWidget(id, to: center, on: surface)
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

    /// `nil` goes back to the theme's.
    func setMonochrome(_ isMonochrome: Bool?, for id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.setMonochrome(isMonochrome, for: id)
            return true
        }
    }

    /// `nil` goes back to the theme's.
    func setFont(_ font: WidgetFont?, for id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.setFont(font, for: id)
            return true
        }
    }

    /// `nil` goes back to the theme's.
    func setCornerRadius(_ radius: Double?, for id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.setCornerRadius(radius, for: id)
            return true
        }
    }

    /// `nil` goes back to the theme's.
    func setShadow(_ hasShadow: Bool?, for id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.setShadow(hasShadow, for: id)
            return true
        }
    }

    /// The widget takes the theme's corners and shadow again, in one change.
    func useThemeShape(for id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.setCornerRadius(nil, for: id)
            layout.setShadow(nil, for: id)
            return true
        }
    }

    /// `nil` goes back to the theme's.
    func setBackground(_ background: WidgetBackground?, for id: WidgetInstance.ID, on surface: Surface) {
        update(surface) { layout in
            layout.setBackground(background, for: id)
            return true
        }
    }

    /// Changes the surface's theme, which every widget follows unless it has its own look.
    func updateTheme(on surface: Surface, _ change: (inout Theme) -> Void) {
        update(surface) { layout in
            change(&layout.theme)
            return true
        }
    }

    /// Every widget on the surface takes the theme's background, font and monochrome again.
    func useThemeForAllWidgets(on surface: Surface) {
        update(surface) { layout in
            layout.useThemeForAllWidgets()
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

extension LayoutModel {
    /// Puts `layout` on the surface in place of what's there, as it fits on the main display: whatever doesn't
    /// fit is left out.
    func replace(_ surface: Surface, with layout: SurfaceLayout) {
        let fitted = layout.shown(in: space(on: surface))
        update(surface) { current in
            current = fitted
            return true
        }
    }

    /// Puts back a layout exactly as it was.
    func restore(_ surface: Surface, to layout: SurfaceLayout) {
        update(surface) { current in
            current = layout
            return true
        }
    }
}
