import Foundation
import Testing
@testable import SapphireCore

struct WidgetGridTests {
    private func widget(_ size: WidgetSize, at column: Int, _ row: Int, kind: String = "clock") -> WidgetInstance {
        WidgetInstance(kind: kind, size: size, position: GridPosition(column: column, row: row))
    }

    @Test func spansMatchTheirSizes() {
        #expect(WidgetSize.small.span == GridSpan(columns: 1, rows: 1))
        #expect(WidgetSize.medium.span == GridSpan(columns: 2, rows: 1))
        #expect(WidgetSize.large.span == GridSpan(columns: 2, rows: 2))
        #expect(WidgetSize.wide.span == GridSpan(columns: 4, rows: 1))
    }

    @Test func widgetsCoverTheirCells() {
        #expect(Set(widget(.large, at: 1, 2).cells) == [
            GridPosition(column: 1, row: 2), GridPosition(column: 2, row: 2),
            GridPosition(column: 1, row: 3), GridPosition(column: 2, row: 3),
        ])
    }

    @Test func staysInsideTheGrid() {
        let layout = WidgetGrid(columns: 4, rows: 3)
        #expect(layout.canPlace(.wide, at: GridPosition(column: 0, row: 2)))
        #expect(!layout.canPlace(.wide, at: GridPosition(column: 1, row: 0)))
        #expect(!layout.canPlace(.large, at: GridPosition(column: 0, row: 2)))
        #expect(!layout.canPlace(.small, at: GridPosition(column: -1, row: 0)))
    }

    @Test func refusesOverlaps() {
        var layout = WidgetGrid(columns: 4, rows: 3)
        let addedLarge = layout.add(widget(.large, at: 0, 0))
        #expect(addedLarge)
        let addedOnTop = layout.add(widget(.small, at: 1, 1))
        #expect(!addedOnTop)
        let addedBeside = layout.add(widget(.small, at: 2, 1))
        #expect(addedBeside)
        #expect(layout.widgets.count == 2)
    }

    @Test func refusesBlockedCells() {
        let layout = WidgetGrid(columns: 4, rows: 3)
        let blocked: Set = [GridPosition(column: 2, row: 0)]
        #expect(!layout.canPlace(.wide, at: GridPosition(column: 0, row: 0), blocked: blocked))
        #expect(layout.canPlace(.medium, at: GridPosition(column: 0, row: 0), blocked: blocked))
    }

    @Test func refusesTheSameWidgetTwice() {
        var layout = WidgetGrid(columns: 4, rows: 3)
        let clock = widget(.small, at: 0, 0)
        layout.add(clock)
        var copy = clock
        copy.position = GridPosition(column: 3, row: 2)
        let addedCopy = layout.add(copy)
        #expect(!addedCopy)
    }

    @Test func findsTheFirstFreeSpotRowByRow() {
        let layout = WidgetGrid(columns: 4, rows: 3, widgets: [widget(.medium, at: 0, 0), widget(.small, at: 3, 0)])
        #expect(layout.firstFreePosition(for: .small) == GridPosition(column: 2, row: 0))
        #expect(layout.firstFreePosition(for: .medium) == GridPosition(column: 0, row: 1))
        #expect(layout.firstFreePosition(for: .small, blocked: [GridPosition(column: 2, row: 0)]) == GridPosition(column: 0, row: 1))
    }

    @Test func saysWhenNothingFits() {
        let layout = WidgetGrid(columns: 2, rows: 1, widgets: [widget(.small, at: 0, 0)])
        #expect(layout.firstFreePosition(for: .medium) == nil)
    }

    @Test func movesOnlyToFreeCells() {
        let large = widget(.large, at: 0, 0)
        var layout = WidgetGrid(columns: 4, rows: 3, widgets: [large, widget(.small, at: 3, 2)])
        // Overlapping its own old cells is fine.
        let movedOverItself = layout.move(large.id, to: GridPosition(column: 1, row: 0))
        #expect(movedOverItself)
        let movedOntoOther = layout.move(large.id, to: GridPosition(column: 2, row: 1))
        #expect(!movedOntoOther)
        #expect(layout.widgets.first?.position == GridPosition(column: 1, row: 0))
    }

    @Test func resizesFromTheTopLeft() {
        let clock = widget(.small, at: 2, 0)
        var layout = WidgetGrid(columns: 4, rows: 3, widgets: [clock, widget(.small, at: 2, 1)])
        let grewToMedium = layout.resize(clock.id, to: .medium)
        #expect(grewToMedium)
        let grewToLarge = layout.resize(clock.id, to: .large)
        #expect(!grewToLarge)
        let grewToWide = layout.resize(clock.id, to: .wide)
        #expect(!grewToWide)
        #expect(layout.widgets.first?.size == .medium)
        #expect(layout.widgets.first?.position == GridPosition(column: 2, row: 0))
    }

    @Test func growsInPlaceWhenThereIsRoom() {
        let clock = widget(.small, at: 0, 0)
        var layout = WidgetGrid(columns: 4, rows: 3, widgets: [clock])
        let grew = layout.resizeOrMove(clock.id, to: .large)
        #expect(grew)
        #expect(layout.widgets.first?.position == GridPosition(column: 0, row: 0))
        #expect(layout.widgets.first?.size == .large)
    }

    @Test func movesToGrowWhenBoxedIn() {
        let clock = widget(.small, at: 0, 0)
        var layout = WidgetGrid(columns: 4, rows: 3, widgets: [clock, widget(.small, at: 1, 0, kind: "date")])
        let grew = layout.resizeOrMove(clock.id, to: .medium)
        #expect(grew)
        // Its own old cell counts as free when looking for room.
        #expect(layout.widgets.first?.position == GridPosition(column: 2, row: 0))
        #expect(layout.widgets.first?.size == .medium)
    }

    @Test func staysAsItIsWhenNothingFits() {
        let clock = widget(.small, at: 0, 0)
        var layout = WidgetGrid(columns: 2, rows: 1, widgets: [clock, widget(.small, at: 1, 0, kind: "date")])
        let grew = layout.resizeOrMove(clock.id, to: .medium)
        #expect(!grew)
        #expect(layout.widgets.first?.size == .small)
    }

    @Test func findsRoomIgnoringAWidget() {
        let layout = WidgetGrid(columns: 2, rows: 1, widgets: [widget(.small, at: 0, 0)])
        let id = layout.widgets[0].id
        #expect(layout.firstFreePosition(for: .medium) == nil)
        #expect(layout.firstFreePosition(for: .medium, ignoring: id) == GridPosition(column: 0, row: 0))
    }

    @Test func changesOptionsPrivacyAndRemoves() {
        let clock = widget(.small, at: 0, 0)
        var layout = WidgetGrid(columns: 2, rows: 2, widgets: [clock])
        layout.setOptions(.object(["seconds": .bool(true)]), for: clock.id)
        layout.setPrivacy(.redacted, for: clock.id)
        #expect(layout.widgets.first?.options == .object(["seconds": .bool(true)]))
        #expect(layout.widgets.first?.privacy == .redacted)
        layout.setPrivacy(nil, for: clock.id)
        #expect(layout.widgets.first?.privacy == nil)
        layout.remove(clock.id)
        #expect(layout.widgets.isEmpty)
    }

    @Test func decodingKeepsEverythingUntilNormalized() throws {
        // Two widgets on the same cell, and one hanging off the grid, as a hand-edited file might have.
        let json = #"""
        {"columns": 3, "rows": 2, "widgets": [
          {"id": "00000000-0000-0000-0000-000000000001", "kind": "clock", "size": "small",
           "position": {"column": 0, "row": 0}, "options": {}},
          {"id": "00000000-0000-0000-0000-000000000002", "kind": "date", "size": "small",
           "position": {"column": 0, "row": 0}, "options": {}},
          {"id": "00000000-0000-0000-0000-000000000003", "kind": "battery", "size": "wide",
           "position": {"column": 0, "row": 1}, "options": {}}
        ]}
        """#
        let layout = try JSONDecoder().decode(WidgetGrid.self, from: Data(json.utf8))
        #expect(layout.widgets.count == 3)
        let normalized = layout.normalized()
        #expect(normalized.widgets.map(\.kind) == ["clock"])
    }

    @Test func normalizingDropsWidgetsOnNewlyBlockedCells() {
        let layout = WidgetGrid(columns: 3, rows: 1, widgets: [widget(.small, at: 0, 0), widget(.small, at: 1, 0, kind: "date")])
        #expect(layout.normalized(blocked: [GridPosition(column: 1, row: 0)]).widgets.map(\.kind) == ["clock"])
    }

    @Test func roundTripsThroughJSON() throws {
        let layout = WidgetGrid(columns: 5, rows: 4, widgets: [
            WidgetInstance(kind: "nowPlaying", size: .medium, position: GridPosition(column: 1, row: 2),
                           options: .object(["controls": .bool(true)]), privacy: .redacted),
        ])
        let decoded = try JSONDecoder().decode(WidgetGrid.self, from: JSONEncoder().encode(layout))
        #expect(decoded == layout)
    }
}
