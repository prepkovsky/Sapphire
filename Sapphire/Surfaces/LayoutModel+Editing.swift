import Foundation
import CoreGraphics
import SapphireCore
import SapphireWidgets

/// The changes Settings and the editor make, so both follow the same rules.
extension LayoutModel {
    func widget(_ id: WidgetInstance.ID, on target: LayoutTarget) -> WidgetInstance? {
        document.layout(for: target).widgets.first { $0.id == id }
    }

    /// An action on a widget as Undo names it, such as "Move Clock".
    private func edit(_ action: String, _ id: WidgetInstance.ID, on target: LayoutTarget, key: LayoutEdit.Key? = nil) -> LayoutEdit {
        let name = widget(id, on: target).flatMap { WidgetCatalog.kind($0.kind)?.displayName }
        return LayoutEdit(name.map { "\(action) \($0)" } ?? action, key: key, widget: id)
    }

    /// Adds a widget in the first free spot from the top left, at its default size or, if that doesn't fit, a
    /// smaller one. Returns `nil` if there's no room at all.
    @discardableResult
    func addWidget(_ kind: WidgetKind, on target: LayoutTarget) -> WidgetInstance? {
        let space = space(on: target)
        return add(kind, on: target) { layout, size in layout.firstFreeCenter(for: size, in: space) }
    }

    /// Adds a widget centred as near `point` as it fits, `point` being in the main display's points. Tries the
    /// default size first, then smaller ones. Returns `nil` if none fits anywhere near.
    @discardableResult
    func addWidget(_ kind: WidgetKind, near point: CGPoint, on target: LayoutTarget) -> WidgetInstance? {
        let space = space(on: target)
        return add(kind, on: target) { layout, size in
            let points = size.points
            let wanted = space.center(of: CGRect(x: point.x - points.width / 2, y: point.y - points.height / 2,
                                                 width: points.width, height: points.height))
            return layout.nearestFreeCenter(for: size, near: wanted, in: space, within: Self.dropReach)
        }
    }

    /// How far, in points, a widget dropped where it doesn't fit may be moved to the nearest place it does.
    static let dropReach: CGFloat = 160

    private func add(_ kind: WidgetKind, on target: LayoutTarget,
                     place: (SurfaceLayout, WidgetSize) -> RelativePoint?) -> WidgetInstance? {
        guard kind.allows(target.surface) else { return nil }
        let space = space(on: target)
        let sizes = [kind.defaultSize] + kind.sizes.dropFirst().sorted { $0.area < $1.area }
        var added: WidgetInstance?
        let id = UUID()
        update(target, as: LayoutEdit("Add \(kind.displayName)", widget: id)) { layout in
            for size in sizes {
                guard let center = place(layout, size) else { continue }
                let widget = WidgetInstance(id: id, kind: kind.id, size: size, center: center, options: kind.defaultOptions)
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
    func resizeWidget(_ id: WidgetInstance.ID, to size: WidgetSize, on target: LayoutTarget) -> Bool {
        if widget(id, on: target)?.size == size { return true }
        let space = space(on: target)
        return update(target, as: edit("Resize", id, on: target)) { $0.resize(id, to: size, in: space) }
    }

    /// Resizes with the top-left corner at `corner`, in the main display's points, or as near it as the new size
    /// fits. Returns `false` if it fits nowhere.
    @discardableResult
    func resizeWidget(_ id: WidgetInstance.ID, to size: WidgetSize, corner: CGPoint, on target: LayoutTarget) -> Bool {
        let space = space(on: target)
        return update(target, as: edit("Resize", id, on: target)) { $0.resize(id, to: size, corner: corner, in: space) }
    }

    /// Moves a widget so its centre is at `center`, or as near it as it fits within `reach` points, on the target's
    /// display. Returns `false` if it fits nowhere that close.
    @discardableResult
    func moveWidget(_ id: WidgetInstance.ID, to center: RelativePoint, on target: LayoutTarget, reach: CGFloat = 0) -> Bool {
        guard let widget = widget(id, on: target) else { return false }
        if widget.center == center { return true }
        let space = space(on: target)
        // Moves of one widget run together, so a widget nudged with the arrow keys goes back in one step.
        return update(target, as: edit("Move", id, on: target, key: .move(id))) { layout in
            guard let place = layout.nearestFreeCenter(for: widget.size, near: center, in: space, ignoring: id, within: reach)
            else { return false }
            return layout.move(id, to: place, in: space)
        }
    }

    /// Moves a widget by up to `offset` points from where the target's display shows it, stopping against whatever's
    /// in the way. Returns `false` if it can't move that way at all.
    @discardableResult
    func nudgeWidget(_ id: WidgetInstance.ID, by offset: CGSize, on target: LayoutTarget) -> Bool {
        var layout = shown(on: target)
        guard layout.nudge(id, by: offset, in: space(on: target)),
              let center = layout.widgets.first(where: { $0.id == id })?.center
        else { return false }
        return moveWidget(id, to: center, on: target)
    }

    func removeWidget(_ id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: edit("Delete", id, on: target)) { layout in
            layout.remove(id)
            return true
        }
    }

    /// Empties what `target` shows: the display's own widgets if it has them, otherwise the shared ones, on every
    /// display that shows them. The theme stays.
    func removeAllWidgets(on target: LayoutTarget) {
        update(target, as: LayoutEdit("Remove All Widgets")) { layout in
            layout = SurfaceLayout(theme: layout.theme)
            return true
        }
    }

    /// `nil` goes back to the widget's default.
    func setPrivacy(_ privacy: PrivacyLevel?, for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Lock Screen Privacy", widget: id)) { layout in
            layout.setPrivacy(privacy, for: id)
            return true
        }
    }

    /// Picks a layout for the widget's current size.
    func setVariant(_ variant: String, for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Layout", widget: id)) { layout in
            layout.setVariant(variant, for: id)
            return true
        }
    }

    /// `nil` goes back to the theme's.
    func setMonochrome(_ isMonochrome: Bool?, for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Monochrome", widget: id)) { layout in
            layout.setMonochrome(isMonochrome, for: id)
            return true
        }
    }

    /// Whether the widget's album cover stays in colour while it's monochrome.
    func setArtworkInColor(_ keepsArtworkInColor: Bool, for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Album Cover in Colour", widget: id)) { layout in
            layout.setArtworkInColor(keepsArtworkInColor, for: id)
            return true
        }
    }

    /// Monochrome, and whether the album cover keeps its colour, both go back to the theme's.
    func useThemeMonochrome(for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Use Theme's Setting", widget: id)) { layout in
            layout.setMonochrome(nil, for: id)
            layout.setArtworkInColor(nil, for: id)
            return true
        }
    }

    /// `nil` goes back to the theme's.
    func setFont(_ font: WidgetFont?, for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Font", widget: id)) { layout in
            layout.setFont(font, for: id)
            return true
        }
    }

    /// `nil` goes back to the theme's.
    func setCornerRadius(_ radius: Double?, for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Corners", key: .corners(id), widget: id)) { layout in
            layout.setCornerRadius(radius, for: id)
            return true
        }
    }

    /// `nil` goes back to the theme's.
    func setShadow(_ hasShadow: Bool?, for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Shadow", widget: id)) { layout in
            layout.setShadow(hasShadow, for: id)
            return true
        }
    }

    /// The widget takes the theme's corners and shadow again, in one change.
    func useThemeShape(for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Use Theme's Shape", widget: id)) { layout in
            layout.setCornerRadius(nil, for: id)
            layout.setShadow(nil, for: id)
            return true
        }
    }

    /// `nil` goes back to the theme's.
    func setBackground(_ background: WidgetBackground?, for id: WidgetInstance.ID, on target: LayoutTarget) {
        update(target, as: LayoutEdit("Background", key: .background(id), widget: id)) { layout in
            layout.setBackground(background, for: id)
            return true
        }
    }

    /// Changes the surface's theme, which every widget on every display follows unless it has its own look.
    func updateTheme(on surface: Surface, _ change: (inout Theme) -> Void) {
        update(LayoutTarget(surface: surface), as: LayoutEdit("Theme", key: .theme(surface))) { layout in
            change(&layout.theme)
            return true
        }
    }

    /// Every widget on the surface, on every display, takes the theme's whole look again.
    func useThemeForAllWidgets(on surface: Surface) {
        updateDocument(LayoutTarget(surface: surface), as: LayoutEdit("Use Theme for All Widgets")) {
            $0.useThemeForAllWidgets(on: surface)
        }
    }

    /// Gives the display widgets of its own on the surface, starting as copies of those it showed.
    func giveOwnLayout(to display: DisplayInfo, on surface: Surface) {
        updateDocument(LayoutTarget(surface: surface, display: display.id), as: LayoutEdit("Own Widgets for \(display.name)")) {
            $0.giveOwnLayout(to: display.id, named: display.name, on: surface)
        }
    }

    /// The display shows the shared widgets on the surface again; its own are gone.
    func removeOwnLayout(of display: DisplayID, on surface: Surface) {
        updateDocument(LayoutTarget(surface: surface, display: display), as: LayoutEdit("Use Shared Widgets")) {
            $0.removeOwnLayout(of: display, on: surface)
        }
    }

    /// Removes the display's own widgets on both surfaces, for one that's no longer used.
    func forgetDisplay(_ display: DisplayID) {
        updateDocument(LayoutTarget(surface: .lockScreen, display: display), as: LayoutEdit("Forget Display")) { document in
            for surface in Surface.allCases { document.removeOwnLayout(of: display, on: surface) }
        }
    }

    /// A widget's options as its own type, or the defaults if they don't decode.
    static func options<Widget: SapphireWidget>(of widget: WidgetInstance, as type: Widget.Type) -> Widget.Options {
        (try? widget.options.decode(Widget.Options.self)) ?? Widget.defaultOptions
    }

    /// Changes one of a widget's options, keeping the rest.
    func updateOptions<Widget: SapphireWidget>(of id: WidgetInstance.ID, as type: Widget.Type, on target: LayoutTarget,
                                               _ change: (inout Widget.Options) -> Void) {
        guard let widget = widget(id, on: target) else { return }
        var options = Self.options(of: widget, as: type)
        change(&options)
        guard let encoded = try? JSONValue(encoding: options) else { return }
        // Typing runs together, so a note's text goes back in one step rather than a letter at a time.
        let name = "\(WidgetCatalog.kind(widget.kind)?.displayName ?? "Widget") Settings"
        update(target, as: LayoutEdit(name, key: .options(id), widget: id)) { layout in
            layout.setOptions(encoded, for: id)
            return true
        }
    }

    /// The photo albums Photo Frame widgets show, on every surface and display. A widget copied to a display's own
    /// layout shares its album with the one it was copied from.
    func photoAlbumsInUse(except id: WidgetInstance.ID? = nil) -> Set<UUID> {
        Set(Surface.allCases
            .flatMap { document.allWidgets(on: $0) }
            .filter { $0.kind == PhotoFrameWidget.kind && $0.id != id }
            .compactMap { Self.options(of: $0, as: PhotoFrameWidget.self).album })
    }

    /// Whether a Now Playing widget shows lyrics: they're turned on, and its size and layout have room for them.
    static func showsLyrics(_ widget: WidgetInstance) -> Bool {
        hasRoomForLyrics(widget) && options(of: widget, as: NowPlayingWidget.self).showsLyrics
    }

    static func hasRoomForLyrics(_ widget: WidgetInstance) -> Bool {
        guard widget.kind == NowPlayingWidget.kind, let kind = WidgetCatalog.kind(widget.kind) else { return false }
        return NowPlayingWidget.hasRoomForLyrics(size: widget.size, variant: kind.variant(of: widget))
    }

    func setShowsLyrics(_ shows: Bool, for id: WidgetInstance.ID, on target: LayoutTarget) {
        updateOptions(of: id, as: NowPlayingWidget.self, on: target) { $0.showsLyrics = shows }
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
    /// Puts `layout` on the surface, on every display, in place of what's there, as it fits on the main display:
    /// whatever doesn't fit is left out. Displays with widgets of their own there show it too, except those in
    /// `kept`, which keep theirs, in the new theme, since every display shares the surface's.
    func replace(_ surface: Surface, with layout: SurfaceLayout, keepingOwnWidgetsOf kept: Set<DisplayID> = []) {
        let fitted = layout.shown(in: space(on: LayoutTarget(surface: surface)))
        updateDocument(LayoutTarget(surface: surface), as: LayoutEdit("Use Setup")) { document in
            document[surface] = fitted
            document.removeOwnLayouts(on: surface, except: kept)
        }
    }

    /// Puts the surface back exactly as it was in `earlier`, on every display.
    func restore(_ surface: Surface, from earlier: LayoutDocument) {
        updateDocument(LayoutTarget(surface: surface), as: LayoutEdit("Put Yours Back")) { $0.restore(surface, from: earlier) }
    }
}
