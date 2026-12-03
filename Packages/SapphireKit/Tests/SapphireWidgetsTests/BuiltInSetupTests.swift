import CoreGraphics
import Testing
@testable import SapphireCore
@testable import SapphireWidgets

struct BuiltInSetupTests {
    /// From a 13-inch MacBook at its larger text size to a 27-inch display.
    private static let screens = [
        CGSize(width: 1280, height: 800), CGSize(width: 1440, height: 900), CGSize(width: 1470, height: 956),
        CGSize(width: 1512, height: 982), CGSize(width: 1710, height: 1112), CGSize(width: 1728, height: 1117),
        CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1440),
    ]

    /// The menu bar at the top and the Dock along the bottom.
    private static func space(on surface: Surface, size: CGSize) -> LayoutSpace {
        switch surface {
        case .lockScreen: .lockScreen(size: size)
        case .desktop: .desktop(size: size, visibleArea: CGRect(x: 0, y: 37, width: size.width, height: size.height - 37 - 90))
        }
    }

    @Test func comeWithBothSurfacesAndNamesOfTheirOwn() {
        let names = BuiltInSetup.all.map(\.setup.name)
        #expect((6...8).contains(names.count))
        #expect(Set(names).count == names.count)
        for item in BuiltInSetup.all {
            #expect(item.setup.surfaces == Surface.allCases, "\(item.id)")
            #expect(item.setup.layouts.values.allSatisfy { !$0.widgets.isEmpty }, "\(item.id)")
            #expect(!item.summary.isEmpty)
        }
    }

    @Test func useWidgetsAsTheyCanBeUsed() throws {
        for item in BuiltInSetup.all {
            for (surface, layout) in item.setup.layouts {
                for widget in layout.widgets {
                    let kind = try #require(WidgetCatalog.kind(widget.kind), "\(item.id): \(widget.kind)")
                    #expect(kind.allows(surface), "\(item.id): \(widget.kind)")
                    #expect(kind.sizes.contains(widget.size), "\(item.id): \(widget.kind)")
                    if let variant = widget.variants[widget.size] {
                        #expect(kind.variants(for: widget.size).map(\.id).contains(variant), "\(item.id): \(widget.kind) \(variant)")
                    }
                    #expect(kind.sharedOptions(widget.options) == widget.options, "\(item.id): \(widget.kind) has something personal")
                }
            }
            #expect(SetupSharing.received(item.setup).leftOut == 0)
        }
    }

    @Test func useTheBuiltInThemes() {
        for item in BuiltInSetup.all {
            for layout in item.setup.layouts.values {
                #expect(NamedTheme.builtIn.contains { $0.theme.withFont(layout.theme.font) == layout.theme }, "\(item.id)")
            }
        }
    }

    @Test func fitWhereTheyWereLaidOutWithoutMovingAnything() {
        for item in BuiltInSetup.all {
            for (surface, layout) in item.setup.layouts {
                let fitted = layout.normalized(in: Self.space(on: surface, size: BuiltInSetup.screen))
                #expect(fitted.widgets == layout.widgets, "\(item.id) on the \(surface)")
            }
        }
    }

    @Test(arguments: screens)
    func keepEveryWidgetOnOtherScreens(size: CGSize) {
        for item in BuiltInSetup.all {
            for (surface, layout) in item.setup.layouts {
                let shown = layout.shown(in: Self.space(on: surface, size: size))
                #expect(shown.widgets.count == layout.widgets.count, "\(item.id) on the \(surface) at \(size.width) × \(size.height)")
            }
        }
    }
}
