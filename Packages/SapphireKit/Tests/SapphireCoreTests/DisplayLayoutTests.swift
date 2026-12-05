import CoreGraphics
import Foundation
import Testing
@testable import SapphireCore

struct DisplayLayoutTests {
    private let studio = DisplayID(rawValue: "studio")
    private let tv = DisplayID(rawValue: "tv")
    private let clock = WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.2, y: 0.3))
    private let date = WidgetInstance(kind: "date", size: .small, center: RelativePoint(x: 0.6, y: 0.3))
    private let space = LayoutSpace(size: CGSize(width: 1000, height: 600))

    private var document: LayoutDocument {
        LayoutDocument(lockScreen: SurfaceLayout(widgets: [clock], theme: Theme(cornerRadius: 30)),
                       desktop: SurfaceLayout(widgets: [date]))
    }

    @Test func displaysShowTheSharedLayoutUntilTheyHaveTheirOwn() {
        var document = document
        let onStudio = LayoutTarget(surface: .lockScreen, display: studio)
        #expect(document.layout(for: onStudio) == document.lockScreen)
        #expect(!document.hasOwnLayout(studio, on: .lockScreen))

        document.giveOwnLayout(to: studio, named: "Studio Display", on: .lockScreen)
        let own = document.layout(for: onStudio)
        #expect(document.hasOwnLayout(studio, on: .lockScreen))
        // Copies, in the shared theme, with IDs of their own.
        #expect(own.widgets.map(\.kind) == ["clock"])
        #expect(own.widgets.map(\.id) != [clock.id])
        #expect(own.widgets.map(\.center) == [clock.center])
        #expect(own.theme == document.lockScreen.theme)
        // Only that surface: its desktop, and other displays, still show the shared widgets.
        #expect(!document.hasOwnLayout(studio, on: .desktop))
        #expect(document.layout(for: LayoutTarget(surface: .desktop, display: studio)) == document.desktop)
        #expect(document.layout(for: LayoutTarget(surface: .lockScreen, display: tv)) == document.lockScreen)
    }

    @Test func changesGoWhereTheLayoutCameFrom() {
        var document = document
        document.giveOwnLayout(to: studio, named: "Studio Display", on: .lockScreen)
        let onStudio = LayoutTarget(surface: .lockScreen, display: studio)

        var own = document.layout(for: onStudio)
        let added = own.add(date, in: space)
        #expect(added)
        own.theme.cornerRadius = 8
        document.setLayout(own, for: onStudio)
        #expect(document.layout(for: onStudio).widgets.map(\.kind) == ["clock", "date"])
        #expect(document.lockScreen.widgets == [clock])
        // The theme is the surface's, on every display.
        #expect(document.lockScreen.theme.cornerRadius == 8)

        // A display without its own changes the shared layout.
        let onTV = LayoutTarget(surface: .lockScreen, display: tv)
        var shared = document.layout(for: onTV)
        shared.remove(clock.id)
        document.setLayout(shared, for: onTV)
        #expect(document.lockScreen.widgets.isEmpty)
        #expect(document.layout(for: onStudio).widgets.count == 2)
    }

    @Test func goingBackToTheSharedLayoutForgetsTheDisplaysOwn() {
        var document = document
        document.giveOwnLayout(to: studio, named: "Studio Display", on: .lockScreen)
        document.giveOwnLayout(to: studio, named: "Studio Display", on: .desktop)
        document.removeOwnLayout(of: studio, on: .lockScreen)
        #expect(!document.hasOwnLayout(studio, on: .lockScreen))
        #expect(document.displays.count == 1)
        document.removeOwnLayout(of: studio, on: .desktop)
        #expect(document.displays.isEmpty)
    }

    @Test func displaysPickedKeepTheirOwnWhenTheRestGoBack() {
        var document = document
        document.giveOwnLayout(to: studio, named: "Studio Display", on: .lockScreen)
        document.giveOwnLayout(to: tv, named: "TV", on: .lockScreen)
        let studioWidgets = document.layout(for: LayoutTarget(surface: .lockScreen, display: studio)).widgets
        document.removeOwnLayouts(on: .lockScreen, except: [studio])
        #expect(document.hasOwnLayout(studio, on: .lockScreen))
        #expect(document.layout(for: LayoutTarget(surface: .lockScreen, display: studio)).widgets == studioWidgets)
        #expect(!document.hasOwnLayout(tv, on: .lockScreen))
    }

    @Test func givingAnOwnLayoutTwiceKeepsTheFirst() {
        var document = document
        document.giveOwnLayout(to: studio, named: "Studio Display", on: .lockScreen)
        let first = document.layout(for: LayoutTarget(surface: .lockScreen, display: studio))
        document.giveOwnLayout(to: studio, named: "Studio Display", on: .lockScreen)
        #expect(document.layout(for: LayoutTarget(surface: .lockScreen, display: studio)) == first)
    }

    @Test func restoresASurfaceOnEveryDisplay() {
        var earlier = document
        earlier.giveOwnLayout(to: studio, named: "Studio Display", on: .lockScreen)
        earlier.giveOwnLayout(to: tv, named: "TV", on: .desktop)
        var document = earlier
        document.lockScreen = SurfaceLayout(widgets: [date], theme: Theme(cornerRadius: 2))
        document.removeOwnLayouts(on: .lockScreen)
        document.removeOwnLayout(of: tv, on: .desktop)
        #expect(!document.hasOwnLayout(studio, on: .lockScreen))

        document.restore(.lockScreen, from: earlier)
        #expect(document.lockScreen == earlier.lockScreen)
        #expect(document.layout(for: LayoutTarget(surface: .lockScreen, display: studio))
                == earlier.layout(for: LayoutTarget(surface: .lockScreen, display: studio)))
        // The desktop isn't touched.
        #expect(!document.hasOwnLayout(tv, on: .desktop))
    }

    @Test func tellsWhichSurfacesChanged() {
        let earlier = self.document
        var document = earlier
        #expect(!document.differs(from: earlier, on: .lockScreen))

        // A display's own widgets count, even when the shared ones are the same.
        document.giveOwnLayout(to: studio, named: "Studio Display", on: .lockScreen)
        #expect(document.differs(from: earlier, on: .lockScreen))
        #expect(!document.differs(from: earlier, on: .desktop))

        let withStudio = document
        document.desktop.theme.cornerRadius = 4
        #expect(!document.differs(from: withStudio, on: .lockScreen))
        #expect(document.differs(from: withStudio, on: .desktop))
    }

    @Test func theThemeReachesEveryDisplaysWidgets() {
        var document = LayoutDocument(
            lockScreen: SurfaceLayout(widgets: [WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.2, y: 0.3), font: .serif)]),
            desktop: SurfaceLayout())
        document.giveOwnLayout(to: studio, named: "Studio Display", on: .lockScreen)
        #expect(document.allWidgets(on: .lockScreen).filter(\.hasOwnAppearance).count == 2)
        document.useThemeForAllWidgets(on: .lockScreen)
        #expect(document.allWidgets(on: .lockScreen).allSatisfy { !$0.hasOwnAppearance })
    }
}
