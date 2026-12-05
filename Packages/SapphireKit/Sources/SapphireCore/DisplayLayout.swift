import Foundation

/// A display, by the UUID macOS gives it: the same each time it's plugged in, and after a restart.
public struct DisplayID: RawRepresentable, Hashable, Codable, Sendable {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// A display with widgets of its own on the lock screen, the desktop or both, in place of those every other display
/// shows. The surfaces' themes are shared by every display.
public struct DisplayLayout: Hashable, Codable, Sendable {
    public var id: DisplayID
    /// As macOS names it, to say which display it is while it isn't connected.
    public var name: String
    /// `nil` shows the widgets every display shares.
    public var lockScreen: [WidgetInstance]?
    public var desktop: [WidgetInstance]?

    public init(id: DisplayID, name: String, lockScreen: [WidgetInstance]? = nil, desktop: [WidgetInstance]? = nil) {
        self.id = id
        self.name = name
        self.lockScreen = lockScreen
        self.desktop = desktop
    }

    public subscript(surface: Surface) -> [WidgetInstance]? {
        get {
            switch surface {
            case .lockScreen: lockScreen
            case .desktop: desktop
            }
        }
        set {
            switch surface {
            case .lockScreen: lockScreen = newValue
            case .desktop: desktop = newValue
            }
        }
    }

    var isEmpty: Bool { lockScreen == nil && desktop == nil }
}

/// Which layout to show or change: the one a surface's displays share, or what one display shows, which is its own
/// layout if it has one and the shared one otherwise.
public struct LayoutTarget: Hashable, Sendable {
    public var surface: Surface
    /// `nil` for the shared layout, as the main display shows it.
    public var display: DisplayID?

    public init(surface: Surface, display: DisplayID? = nil) {
        self.surface = surface
        self.display = display
    }

    /// The shared layouts, which most changes are to.
    public static let lockScreen = LayoutTarget(surface: .lockScreen)
    public static let desktop = LayoutTarget(surface: .desktop)
}

extension LayoutDocument {
    /// The layout `target` shows: the display's own widgets, in the surface's theme, or the shared layout.
    public func layout(for target: LayoutTarget) -> SurfaceLayout {
        let shared = self[target.surface]
        guard let widgets = ownWidgets(of: target) else { return shared }
        return SurfaceLayout(widgets: widgets, theme: shared.theme)
    }

    /// Puts back what `layout(for:)` gave, changed: the widgets where they came from, and the theme on the surface.
    public mutating func setLayout(_ layout: SurfaceLayout, for target: LayoutTarget) {
        if ownWidgets(of: target) != nil, let index = displayIndex(target.display) {
            displays[index][target.surface] = layout.widgets
            self[target.surface].theme = layout.theme
        } else {
            self[target.surface] = layout
        }
    }

    public func hasOwnLayout(_ display: DisplayID, on surface: Surface) -> Bool {
        ownWidgets(of: LayoutTarget(surface: surface, display: display)) != nil
    }

    /// Gives the display widgets of its own on the surface, starting as copies of the shared ones. The copies have
    /// new IDs, so nothing that goes by a widget's ID mixes them up with the widgets they were copied from.
    public mutating func giveOwnLayout(to display: DisplayID, named name: String, on surface: Surface) {
        guard !hasOwnLayout(display, on: surface) else { return }
        let copies = self[surface].widgets.map { widget in
            var copy = widget
            copy.id = UUID()
            return copy
        }
        if let index = displayIndex(display) {
            displays[index].name = name
            displays[index][surface] = copies
        } else {
            var added = DisplayLayout(id: display, name: name)
            added[surface] = copies
            displays.append(added)
        }
    }

    /// The display shows the shared widgets on the surface again, and its own are gone.
    public mutating func removeOwnLayout(of display: DisplayID, on surface: Surface) {
        guard let index = displayIndex(display) else { return }
        displays[index][surface] = nil
        if displays[index].isEmpty { displays.remove(at: index) }
    }

    /// Every display shows the shared widgets on the surface, except those in `kept`, which keep their own.
    public mutating func removeOwnLayouts(on surface: Surface, except kept: Set<DisplayID> = []) {
        for display in displays.map(\.id) where !kept.contains(display) { removeOwnLayout(of: display, on: surface) }
    }

    /// The surface as it was in `earlier`, shared and on each display. The other surface stays as it is.
    public mutating func restore(_ surface: Surface, from earlier: LayoutDocument) {
        self[surface] = earlier[surface]
        removeOwnLayouts(on: surface)
        for display in earlier.displays {
            guard let widgets = display[surface] else { continue }
            if let index = displayIndex(display.id) {
                displays[index][surface] = widgets
            } else {
                var added = DisplayLayout(id: display.id, name: display.name)
                added[surface] = widgets
                displays.append(added)
            }
        }
    }

    /// Whether the surface looks different in `other` on any display: its shared layout, or a display's own widgets.
    public func differs(from other: LayoutDocument, on surface: Surface) -> Bool {
        self[surface] != other[surface] || ownWidgets(on: surface) != other.ownWidgets(on: surface)
    }

    private func ownWidgets(on surface: Surface) -> [DisplayID: [WidgetInstance]] {
        Dictionary(displays.compactMap { display in display[surface].map { (display.id, $0) } },
                   uniquingKeysWith: { first, _ in first })
    }

    /// Every widget on the surface: the shared ones, then each display's own.
    public func allWidgets(on surface: Surface) -> [WidgetInstance] {
        self[surface].widgets + displays.flatMap { $0[surface] ?? [] }
    }

    /// Every widget on the surface takes its theme's whole look again, on every display.
    public mutating func useThemeForAllWidgets(on surface: Surface) {
        self[surface].useThemeForAllWidgets()
        for index in displays.indices {
            guard let widgets = displays[index][surface] else { continue }
            var layout = SurfaceLayout(widgets: widgets, theme: self[surface].theme)
            layout.useThemeForAllWidgets()
            displays[index][surface] = layout.widgets
        }
    }

    private func ownWidgets(of target: LayoutTarget) -> [WidgetInstance]? {
        displayIndex(target.display).flatMap { displays[$0][target.surface] }
    }

    private func displayIndex(_ display: DisplayID?) -> Int? {
        guard let display else { return nil }
        return displays.firstIndex { $0.id == display }
    }
}
