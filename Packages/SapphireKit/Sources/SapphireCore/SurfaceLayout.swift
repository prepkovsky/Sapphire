import CoreGraphics

/// The widgets on one surface, each placed freely by its centre. Every change keeps the rules on the screen it's
/// made for: widgets stay inside it, never overlap, and never cover what's blocked, such as the lock screen's clock
/// or password field.
///
/// The screen comes in as a `LayoutSpace` rather than being stored, since one layout is shown on every display.
public struct SurfaceLayout: Hashable, Sendable {
    public private(set) var widgets: [WidgetInstance]
    /// The look the widgets share, unless one has its own.
    public var theme: Theme

    /// Takes the widgets as they are. Call `normalized(in:)` before showing them.
    public init(widgets: [WidgetInstance] = [], theme: Theme = .standard) {
        self.widgets = widgets
        self.theme = theme
    }

    /// Whether `frame` is a place a widget may go. `ignoring` leaves a widget out, so it can be tested against its
    /// own new place.
    public func canPlace(_ frame: CGRect, in space: LayoutSpace, ignoring id: WidgetInstance.ID? = nil) -> Bool {
        space.allows(frame) && !widgets.contains { $0.id != id && space.frame(of: $0).overlaps(frame) }
    }

    public func canPlace(_ size: WidgetSize, at center: RelativePoint, in space: LayoutSpace,
                         ignoring id: WidgetInstance.ID? = nil) -> Bool {
        canPlace(space.frame(of: size, at: center), in: space, ignoring: id)
    }

    /// The place for `size` nearest to `target`, if there's one within `maxDistance` points. Looks at every spot
    /// 4 pt apart, which is quick enough for a drop, then at every point around the nearest of those, so a widget
    /// dropped over another ends up flush against it.
    public func nearestFreeCenter(
        for size: WidgetSize,
        near target: RelativePoint,
        in space: LayoutSpace,
        ignoring id: WidgetInstance.ID? = nil,
        within maxDistance: CGFloat = .infinity
    ) -> RelativePoint? {
        let wanted = space.frame(of: size, at: target)
        if canPlace(wanted, in: space, ignoring: id) { return target }
        guard let range = space.cornerRange(for: wanted.size) else { return nil }
        let others = widgets.filter { $0.id != id }.map(space.frame(of:)) + space.blocked
        let step: CGFloat = 4
        var nearest: (corner: CGPoint, distance: CGFloat)?
        func consider(_ x: CGFloat, _ y: CGFloat) {
            let distance = hypot(x - wanted.minX, y - wanted.minY)
            guard distance <= maxDistance, distance < nearest?.distance ?? .infinity else { return }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: wanted.size)
            if !others.contains(where: { $0.overlaps(frame) }) {
                nearest = (frame.origin, distance)
            }
        }
        // Start from the wanted spot as it would sit on the screen, so a spot just off the edge stays in line.
        let clampedX = min(max(wanted.minX, range.x.lowerBound), range.x.upperBound)
        let clampedY = min(max(wanted.minY, range.y.lowerBound), range.y.upperBound)
        for x in Self.positions(in: range.x, through: clampedX, step: step) {
            for y in Self.positions(in: range.y, through: clampedY, step: step) {
                consider(x, y)
            }
        }
        if let coarse = nearest?.corner {
            for x in stride(from: coarse.x - step + 1, to: coarse.x + step, by: 1) where range.x.contains(x) {
                for y in stride(from: coarse.y - step + 1, to: coarse.y + step, by: 1) where range.y.contains(y) {
                    consider(x, y)
                }
            }
        }
        return nearest.map { space.center(of: CGRect(origin: $0.corner, size: wanted.size)) }
    }

    /// The first place `size` fits, going along rows from the top left, starting at the area's inset edge.
    public func firstFreeCenter(for size: WidgetSize, in space: LayoutSpace) -> RelativePoint? {
        let points = size.points
        let area = space.area.insetBy(dx: LayoutSpace.edgeInset, dy: LayoutSpace.edgeInset)
        for y in stride(from: area.minY, through: area.maxY - points.height, by: 8) {
            for x in stride(from: area.minX, through: area.maxX - points.width, by: 8) {
                let frame = CGRect(origin: CGPoint(x: x, y: y), size: points)
                if canPlace(frame, in: space) { return space.center(of: frame) }
            }
        }
        return nil
    }

    /// Where a widget dragged to `frame` would land: lined up with the guides unless `snapping` is off, and
    /// whether it may go there. The editor and the lock screen both arrange widgets this way.
    public func dragTarget(for id: WidgetInstance.ID, at frame: CGRect, in space: LayoutSpace,
                           snapping: Bool) -> (snapped: SnapResult, fits: Bool) {
        let others = widgets.filter { $0.id != id }.map(space.frame(of:))
        let snapped = snapping ? space.snap(frame, to: others) : SnapResult(frame: frame)
        return (snapped, canPlace(snapped.frame, in: space, ignoring: id))
    }

    /// Adds the widget where it says it is. Returns `false`, and changes nothing, if it doesn't fit there.
    @discardableResult
    public mutating func add(_ widget: WidgetInstance, in space: LayoutSpace) -> Bool {
        guard !widgets.contains(where: { $0.id == widget.id }), canPlace(space.frame(of: widget), in: space) else { return false }
        widgets.append(widget)
        return true
    }

    @discardableResult
    public mutating func move(_ id: WidgetInstance.ID, to center: RelativePoint, in space: LayoutSpace) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }),
              canPlace(widgets[index].size, at: center, in: space, ignoring: id)
        else { return false }
        widgets[index].center = center
        return true
    }

    /// Slides a widget by up to `offset` points, a point at a time, and stops where the next point would leave the
    /// area or cover something: it comes to rest against a neighbour or an edge rather than not moving at all.
    /// Returns `false`, and changes nothing, if it can't move that way.
    @discardableResult
    public mutating func nudge(_ id: WidgetInstance.ID, by offset: CGSize, in space: LayoutSpace) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return false }
        let start = space.frame(of: widgets[index])
        let steps = Int(max(abs(offset.width), abs(offset.height)).rounded(.up))
        var reached: CGRect?
        for step in stride(from: 1, through: steps, by: 1) {
            let share = CGFloat(step) / CGFloat(steps)
            let frame = start.offsetBy(dx: (offset.width * share).rounded(), dy: (offset.height * share).rounded())
            guard canPlace(frame, in: space, ignoring: id) else { break }
            reached = frame
        }
        guard let reached else { return false }
        widgets[index].center = space.center(of: reached)
        return true
    }

    /// Resizes with the top-left corner where it is. Returns `false`, and changes nothing, if the new size doesn't
    /// fit there.
    @discardableResult
    public mutating func resize(_ id: WidgetInstance.ID, to size: WidgetSize, in space: LayoutSpace) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return false }
        return resize(id, to: size, corner: space.frame(of: widgets[index]).origin, in: space, within: 0)
    }

    /// Resizes with the top-left corner at `corner` if it fits there, or as near it as it fits within `maxDistance`:
    /// growing into something, it shifts the least it can rather than jumping elsewhere. Returns `false`, and
    /// changes nothing, if it fits nowhere that close.
    @discardableResult
    public mutating func resize(_ id: WidgetInstance.ID, to size: WidgetSize, corner: CGPoint, in space: LayoutSpace,
                                within maxDistance: CGFloat = .infinity) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return false }
        let wanted = space.center(of: CGRect(origin: corner, size: size.points))
        guard let center = nearestFreeCenter(for: size, near: wanted, in: space, ignoring: id, within: maxDistance)
        else { return false }
        widgets[index].size = size
        widgets[index].center = center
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

    /// Picks a layout for the widget's current size. Its other sizes keep theirs.
    public mutating func setVariant(_ variant: String, for id: WidgetInstance.ID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].variants[widgets[index].size] = variant
    }

    /// The widget's own background. `nil` goes back to the theme's.
    public mutating func setBackground(_ background: WidgetBackground?, for id: WidgetInstance.ID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].background = background
    }

    /// `nil` goes back to the theme's.
    public mutating func setMonochrome(_ isMonochrome: Bool?, for id: WidgetInstance.ID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].isMonochrome = isMonochrome
    }

    /// Whether the widget's album cover stays in colour while it's monochrome. `nil` goes back to the theme's.
    public mutating func setArtworkInColor(_ keepsArtworkInColor: Bool?, for id: WidgetInstance.ID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].keepsArtworkInColor = keepsArtworkInColor
    }

    /// `nil` goes back to the theme's.
    public mutating func setFont(_ font: WidgetFont?, for id: WidgetInstance.ID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].font = font
    }

    /// The widget's own corners, in points. `nil` goes back to the theme's.
    public mutating func setCornerRadius(_ radius: Double?, for id: WidgetInstance.ID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].cornerRadius = radius
    }

    /// `nil` goes back to the theme's.
    public mutating func setShadow(_ hasShadow: Bool?, for id: WidgetInstance.ID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].hasShadow = hasShadow
    }

    /// Every widget takes the theme's whole look again.
    public mutating func useThemeForAllWidgets() {
        for index in widgets.indices {
            widgets[index].background = nil
            widgets[index].cornerRadius = nil
            widgets[index].hasShadow = nil
            widgets[index].font = nil
            widgets[index].isMonochrome = nil
            widgets[index].keepsArtworkInColor = nil
        }
    }

    /// Before themes (layouts version 2), a look for all widgets was set on each of them. What they all share
    /// becomes the theme, so they keep their look and changing the theme changes them all. What they don't share
    /// stays with each widget, over a standard theme, which draws like the standard look they had.
    mutating func moveSharedAppearanceIntoTheme() {
        guard let first = widgets.first else { return }
        if widgets.allSatisfy({ $0.background == first.background }) {
            theme.background = first.background ?? .standard
            for index in widgets.indices { widgets[index].background = nil }
        }
        if widgets.allSatisfy({ ($0.font ?? .standard) == (first.font ?? .standard) }) {
            theme.font = first.font ?? .standard
            for index in widgets.indices { widgets[index].font = nil }
        }
        if widgets.allSatisfy({ ($0.isMonochrome ?? false) == (first.isMonochrome ?? false) }) {
            theme.isMonochrome = first.isMonochrome ?? false
            for index in widgets.indices { widgets[index].isMonochrome = nil }
        }
    }

    public mutating func remove(_ id: WidgetInstance.ID) {
        widgets.removeAll { $0.id == id }
    }

    /// The layout as it can be shown in `space`: each widget, in order, where it is if it fits there, or nudged up
    /// to `nudgeDistance` points to the nearest place it fits, or left out. For a file edited by hand, or a display
    /// of another size than the one the layout was made on.
    public func normalized(in space: LayoutSpace, nudgeDistance: CGFloat = 0) -> SurfaceLayout {
        var layout = SurfaceLayout(theme: theme)
        for var widget in widgets {
            if nudgeDistance > 0,
               let center = layout.nearestFreeCenter(for: widget.size, near: widget.center, in: space, within: nudgeDistance) {
                widget.center = center
            }
            layout.add(widget, in: space)
        }
        return layout
    }

    /// How far a widget may move to fit a screen of another size than the one its layout was made on. Positions
    /// scale with the screen but sizes don't, so neighbours can end up touching.
    public static let nudgeDistance: CGFloat = 120

    /// The layout as every surface shows it on a screen: the editor, Settings' preview and the lock screen alike.
    public func shown(in space: LayoutSpace) -> SurfaceLayout {
        normalized(in: space, nudgeDistance: Self.nudgeDistance)
    }

    /// Steps from `range`'s start to its end, landing exactly on `through` on the way.
    private static func positions(in range: ClosedRange<CGFloat>, through value: CGFloat, step: CGFloat) -> [CGFloat] {
        let below = stride(from: value, through: range.lowerBound, by: -step)
        let above = stride(from: value + step, through: range.upperBound, by: step)
        return Array(below) + Array(above)
    }
}

extension SurfaceLayout: Codable {
    private enum CodingKeys: String, CodingKey {
        case widgets, theme
    }

    /// Layouts from before themes have none, and take the standard one.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        widgets = try container.decode([WidgetInstance].self, forKey: .widgets)
        theme = try container.decodeIfPresent(Theme.self, forKey: .theme) ?? .standard
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(widgets, forKey: .widgets)
        try container.encode(theme, forKey: .theme)
    }
}
