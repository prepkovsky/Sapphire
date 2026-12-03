import CoreGraphics
import Foundation
import Testing
@testable import SapphireCore

struct SurfaceLayoutTests {
    /// A 1000 × 600 pt screen with nothing blocked.
    private let space = LayoutSpace(size: CGSize(width: 1000, height: 600))

    /// A widget whose top-left corner is at `x`, `y` in `space`.
    private func widget(_ size: WidgetSize, at x: CGFloat, _ y: CGFloat, in space: LayoutSpace? = nil,
                        kind: String = "clock") -> WidgetInstance {
        let space = space ?? self.space
        return WidgetInstance(kind: kind, size: size, center: space.center(of: CGRect(origin: CGPoint(x: x, y: y), size: size.points)))
    }

    @Test func sizesAreWholeUnitsWithGaps() {
        #expect(WidgetSize.small.points == CGSize(width: 176, height: 176))
        #expect(WidgetSize.medium.points == CGSize(width: 368, height: 176))
        #expect(WidgetSize.large.points == CGSize(width: 368, height: 368))
        #expect(WidgetSize.wide.points == CGSize(width: 752, height: 176))
    }

    @Test func placesByCentreAndScalesWithTheScreen() {
        let clock = widget(.small, at: 100, 50)
        #expect(space.frame(of: clock) == CGRect(x: 100, y: 50, width: 176, height: 176))
        // Twice as large a screen: the centre moves with it, the size doesn't.
        let large = LayoutSpace(size: CGSize(width: 2000, height: 1200))
        #expect(large.frame(of: clock) == CGRect(x: 288, y: 188, width: 176, height: 176))
    }

    @Test func staysOnTheScreenAndOffBlockedAreas() {
        let blocked = LayoutSpace(size: space.size, blocked: [CGRect(x: 400, y: 0, width: 200, height: 100)])
        let layout = SurfaceLayout()
        #expect(layout.canPlace(CGRect(x: 8, y: 8, width: 176, height: 176), in: space))
        #expect(!layout.canPlace(CGRect(x: 4, y: 8, width: 176, height: 176), in: space))
        #expect(!layout.canPlace(CGRect(x: 900, y: 8, width: 176, height: 176), in: space))
        #expect(!layout.canPlace(CGRect(x: 300, y: 8, width: 176, height: 176), in: blocked))
        #expect(layout.canPlace(CGRect(x: 300, y: 100, width: 176, height: 176), in: blocked))
    }

    @Test func widgetsMayTouchButNotOverlap() {
        let layout = SurfaceLayout(widgets: [widget(.small, at: 100, 100)])
        #expect(layout.canPlace(CGRect(x: 276, y: 100, width: 176, height: 176), in: space))
        #expect(!layout.canPlace(CGRect(x: 275, y: 100, width: 176, height: 176), in: space))
        // A widget never gets in its own way.
        #expect(layout.canPlace(CGRect(x: 120, y: 100, width: 176, height: 176), in: space, ignoring: layout.widgets[0].id))
    }

    @Test func movesAnywhereThatsFree() {
        let clock = widget(.small, at: 100, 100)
        var layout = SurfaceLayout(widgets: [clock, widget(.small, at: 400, 100, kind: "date")])
        let moved = layout.move(clock.id, to: space.center(of: CGRect(x: 137, y: 311, width: 176, height: 176)), in: space)
        #expect(moved)
        #expect(space.frame(of: layout.widgets[0]).origin == CGPoint(x: 137, y: 311))
        let onTop = layout.move(clock.id, to: layout.widgets[1].center, in: space)
        #expect(!onTop)
        #expect(space.frame(of: layout.widgets[0]).origin == CGPoint(x: 137, y: 311))
    }

    @Test func nudgesByWholePoints() {
        let clock = widget(.small, at: 100, 100)
        var layout = SurfaceLayout(widgets: [clock])
        let right = layout.nudge(clock.id, by: CGSize(width: 1, height: 0), in: space)
        let up = layout.nudge(clock.id, by: CGSize(width: 0, height: -10), in: space)
        let missing = layout.nudge(UUID(), by: CGSize(width: 1, height: 0), in: space)
        #expect(right && up && !missing)
        #expect(space.frame(of: layout.widgets[0]).origin == CGPoint(x: 101, y: 90))
    }

    @Test func nudgesUpToANeighbourOrTheEdgeAndNoFurther() {
        let clock = widget(.small, at: 100, 100)
        // 4 pt to the left of the date.
        var layout = SurfaceLayout(widgets: [clock, widget(.small, at: 280, 100, kind: "date")])
        let toNeighbour = layout.nudge(clock.id, by: CGSize(width: 10, height: 0), in: space)
        #expect(toNeighbour)
        #expect(space.frame(of: layout.widgets[0]).origin == CGPoint(x: 104, y: 100))
        let further = layout.nudge(clock.id, by: CGSize(width: 1, height: 0), in: space)
        #expect(!further)
        #expect(space.frame(of: layout.widgets[0]).origin == CGPoint(x: 104, y: 100))

        // The screen's margin stops it the same way.
        let edge = widget(.small, at: 12, 300)
        var alone = SurfaceLayout(widgets: [edge])
        let toEdge = alone.nudge(edge.id, by: CGSize(width: -10, height: 0), in: space)
        let past = alone.nudge(edge.id, by: CGSize(width: -1, height: 0), in: space)
        #expect(toEdge && !past)
        #expect(space.frame(of: alone.widgets[0]).minX == LayoutSpace.margin)
    }

    @Test func findsTheNearestFreeSpot() throws {
        let layout = SurfaceLayout(widgets: [widget(.small, at: 400, 100)])
        // Dropped half over the other widget: it ends up right beside it.
        let wanted = space.center(of: CGRect(x: 500, y: 100, width: 176, height: 176))
        let center = try #require(layout.nearestFreeCenter(for: .small, near: wanted, in: space))
        #expect(space.frame(of: .small, at: center).origin == CGPoint(x: 576, y: 100))
        // Off the 4 pt steps from where it was dropped, it still ends up flush, not a few points away.
        let between = space.center(of: CGRect(x: 502, y: 100, width: 176, height: 176))
        let flush = try #require(layout.nearestFreeCenter(for: .small, near: between, in: space))
        #expect(space.frame(of: .small, at: flush).origin == CGPoint(x: 576, y: 100))
        #expect(layout.nearestFreeCenter(for: .small, near: wanted, in: space, within: 40) == nil)
    }

    @Test func pullsADropJustOffTheScreenBackOn() throws {
        let wanted = space.center(of: CGRect(x: 900, y: -40, width: 176, height: 176))
        let center = try #require(SurfaceLayout().nearestFreeCenter(for: .small, near: wanted, in: space))
        #expect(space.frame(of: .small, at: center).origin == CGPoint(x: 816, y: 8))
    }

    @Test func growsInPlaceOrShiftsTheLeast() {
        // A login-like area across the bottom middle.
        let blocked = LayoutSpace(size: space.size, blocked: [CGRect(x: 300, y: 450, width: 400, height: 150)])
        let player = widget(.medium, at: 316, 200, in: blocked, kind: "nowPlaying")
        var layout = SurfaceLayout(widgets: [player])
        let grew = layout.resize(player.id, to: .large, in: blocked)
        #expect(!grew, "Growing down would cover the blocked area")
        let shifted = layout.resize(player.id, to: .large, corner: CGPoint(x: 316, y: 200), in: blocked)
        #expect(shifted)
        // It moved up just enough to clear the blocked area, flush against it, and kept its left edge.
        #expect(blocked.frame(of: layout.widgets[0]) == CGRect(x: 316, y: 82, width: 368, height: 368))
        let shrank = layout.resize(player.id, to: .medium, corner: CGPoint(x: 316, y: 200), in: blocked)
        #expect(shrank)
        #expect(blocked.frame(of: layout.widgets[0]).origin == CGPoint(x: 316, y: 200))
    }

    @Test func staysAsItIsWhenNothingFits() {
        let tiny = LayoutSpace(size: CGSize(width: 400, height: 200))
        let clock = widget(.small, at: 8, 8, in: tiny)
        var layout = SurfaceLayout(widgets: [clock, widget(.small, at: 200, 8, in: tiny, kind: "date")])
        let grew = layout.resize(clock.id, to: .medium, corner: CGPoint(x: 8, y: 8), in: tiny)
        #expect(!grew)
        #expect(layout.widgets[0].size == .small)
    }

    @Test func addsNewWidgetsFromTheTopLeft() throws {
        let layout = SurfaceLayout(widgets: [widget(.small, at: 32, 32)])
        let center = try #require(layout.firstFreeCenter(for: .small, in: space))
        #expect(space.frame(of: .small, at: center).origin == CGPoint(x: 208, y: 32))
    }

    @Test func keepsWhatFitsOnAnotherScreen() {
        let small = LayoutSpace(size: CGSize(width: 800, height: 500))
        let layout = SurfaceLayout(widgets: [
            widget(.small, at: 200, 100),
            widget(.large, at: 600, 200, kind: "nowPlaying"),
        ])
        // On a smaller screen, the large widget hangs off the edge.
        #expect(layout.normalized(in: small).widgets.count == 1)
        // Nudged, it fits back on.
        let nudged = layout.normalized(in: small, nudgeDistance: 200)
        #expect(nudged.widgets.count == 2)
        #expect(!small.frame(of: nudged.widgets[0]).overlaps(small.frame(of: nudged.widgets[1])))
    }

    @Test func changesOptionsPrivacyAndRemoves() {
        let clock = widget(.small, at: 8, 8)
        var layout = SurfaceLayout(widgets: [clock])
        layout.setOptions(.object(["seconds": .bool(true)]), for: clock.id)
        layout.setPrivacy(.redacted, for: clock.id)
        #expect(layout.widgets.first?.options == .object(["seconds": .bool(true)]))
        #expect(layout.widgets.first?.privacy == .redacted)
        layout.remove(clock.id)
        #expect(layout.widgets.isEmpty)
    }
}

struct AlignmentGuideTests {
    private let space = LayoutSpace(size: CGSize(width: 1000, height: 600))

    @Test func linesUpWithAnotherWidget() {
        let other = CGRect(x: 100, y: 100, width: 176, height: 176)
        // 5 pt below the other widget's top: snaps level with it, and a 16 pt gap to its right is 6 pt away.
        let result = space.snap(CGRect(x: 298, y: 105, width: 176, height: 176), to: [other])
        #expect(result.frame.origin == CGPoint(x: 292, y: 100))
        #expect(result.horizontalGuides == [100])
        #expect(result.verticalGuides == [292])
    }

    @Test func centresOnTheScreen() {
        let result = space.snap(CGRect(x: 416, y: 400, width: 176, height: 176), to: [])
        #expect(result.frame.midX == 500)
        #expect(result.verticalGuides == [500])
    }

    @Test func dragsSnapUnlessToldNotTo() {
        let other = WidgetInstance(kind: "date", size: .small, center: space.center(of: CGRect(x: 100, y: 100, width: 176, height: 176)))
        let layout = SurfaceLayout(widgets: [other])
        let dragged = CGRect(x: 298, y: 105, width: 176, height: 176)
        let snapped = layout.dragTarget(for: UUID(), at: dragged, in: space, snapping: true)
        #expect(snapped.snapped.frame.origin == CGPoint(x: 292, y: 100))
        #expect(snapped.fits)
        let free = layout.dragTarget(for: UUID(), at: dragged, in: space, snapping: false)
        #expect(free.snapped.frame == dragged)
        #expect(free.snapped.verticalGuides.isEmpty)
        // Dragged onto the other widget, it doesn't fit.
        #expect(!layout.dragTarget(for: UUID(), at: CGRect(x: 150, y: 150, width: 176, height: 176), in: space, snapping: false).fits)
    }

    @Test func leavesFramesFarFromAnythingAlone() {
        let frame = CGRect(x: 150, y: 150, width: 176, height: 176)
        let result = space.snap(frame, to: [CGRect(x: 600, y: 400, width: 176, height: 176)])
        #expect(result.frame == frame)
        #expect(result.verticalGuides.isEmpty && result.horizontalGuides.isEmpty)
    }
}

struct DesktopSpaceTests {
    /// A 1000 × 600 pt desktop with a 37 pt menu bar at the top and a 70 pt Dock at the bottom.
    private let space = LayoutSpace.desktop(size: CGSize(width: 1000, height: 600),
                                            visibleArea: CGRect(x: 0, y: 37, width: 1000, height: 493))

    @Test func keepsClearOfTheMenuBarAndTheDock() {
        let layout = SurfaceLayout()
        #expect(!layout.canPlace(CGRect(x: 100, y: 20, width: 176, height: 176), in: space))
        #expect(layout.canPlace(CGRect(x: 100, y: 45, width: 176, height: 176), in: space))
        #expect(layout.canPlace(CGRect(x: 100, y: 346, width: 176, height: 176), in: space))
        #expect(!layout.canPlace(CGRect(x: 100, y: 360, width: 176, height: 176), in: space))
    }

    @Test func knowsWhatsOutsideTheVisibleArea() {
        #expect(space.outsideArea == [CGRect(x: 0, y: 0, width: 1000, height: 37), CGRect(x: 0, y: 530, width: 1000, height: 70)])
        #expect(LayoutSpace(size: space.size).outsideArea.isEmpty)
    }

    @Test func guidesAndNewWidgetsKeepInFromTheVisibleArea() {
        let snapped = space.snap(CGRect(x: 30, y: 72, width: 176, height: 176), to: [])
        #expect(snapped.frame.origin == CGPoint(x: 32, y: 69))
        #expect(snapped.horizontalGuides == [69])
        let first = SurfaceLayout().firstFreeCenter(for: .small, in: space).map { space.frame(of: .small, at: $0) }
        #expect(first?.origin == CGPoint(x: 32, y: 69))
    }

    @Test func movesWidgetsOutFromUnderTheDock() throws {
        let underDock = WidgetInstance(kind: "clock", size: .small,
                                       center: space.center(of: CGRect(x: 100, y: 400, width: 176, height: 176)))
        let shown = SurfaceLayout(widgets: [underDock]).shown(in: space)
        let frame = try #require(shown.widgets.first.map(space.frame(of:)))
        #expect(frame.minX == 100)
        #expect(frame.maxY <= 522)
    }
}
