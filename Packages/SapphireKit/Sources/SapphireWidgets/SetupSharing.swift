import Foundation
import SapphireCore

/// Setups as they're passed on. Going out, they lose everything about the person who made them; coming in, the
/// same again, since a file can say anything, along with widgets this version doesn't have or that can't go where
/// they were put.
public enum SetupSharing {
    /// `layout` as a setup carries it: the widgets this version has that may go on `surface`, with their personal
    /// options gone, lock screen privacy back to each widget's own default, and new IDs. Also how many were left out.
    public static func shared(_ layout: SurfaceLayout, on surface: Surface) -> (layout: SurfaceLayout, leftOut: Int) {
        var widgets: [WidgetInstance] = []
        for widget in layout.widgets {
            guard let kind = WidgetCatalog.kind(widget.kind), kind.allows(surface) else { continue }
            var copy = widget
            copy.id = UUID()
            copy.options = kind.sharedOptions(widget.options)
            copy.privacy = nil
            widgets.append(copy)
        }
        return (SurfaceLayout(widgets: widgets, theme: layout.theme), layout.widgets.count - widgets.count)
    }

    /// The surfaces of `document` as a setup to pass on.
    public static func setup(named name: String, from document: LayoutDocument, surfaces: [Surface] = Surface.allCases) -> Setup {
        Setup(name: name, layouts: Dictionary(uniqueKeysWithValues: surfaces.map { ($0, shared(document[$0], on: $0).layout) }))
    }

    /// A setup that came in, made safe to show and use: see `shared(_:on:)`. Also how many widgets were left out.
    public static func received(_ setup: Setup) -> (setup: Setup, leftOut: Int) {
        var received = setup
        var leftOut = 0
        for (surface, layout) in setup.layouts {
            let shared = shared(layout, on: surface)
            received.layouts[surface] = shared.layout
            leftOut += shared.leftOut
        }
        return (received, leftOut)
    }

    /// What the setup's widgets would send off the Mac, in a steady order.
    public static func onlineServices(in setup: Setup) -> [OnlineService] {
        let used = Set(setup.layouts.values.flatMap(\.widgets).compactMap { widget in
            WidgetCatalog.kind(widget.kind)?.onlineService(for: widget.options)
        })
        return OnlineService.allCases.filter(used.contains)
    }

    /// The setup using only the `allowed` services: a widget using another turns its online part off, or is left
    /// out if it's nothing without it.
    public static func limited(_ setup: Setup, to allowed: Set<OnlineService>) -> Setup {
        var limited = setup
        for (surface, layout) in setup.layouts {
            let widgets = layout.widgets.compactMap { widget -> WidgetInstance? in
                guard let kind = WidgetCatalog.kind(widget.kind),
                      let service = kind.onlineService(for: widget.options), !allowed.contains(service)
                else { return widget }
                guard let options = kind.offlineOptions(widget.options) else { return nil }
                var offline = widget
                offline.options = options
                return offline
            }
            limited.layouts[surface] = SurfaceLayout(widgets: widgets, theme: layout.theme)
        }
        return limited
    }
}
