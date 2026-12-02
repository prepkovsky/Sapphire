import Foundation
import Testing
@testable import SapphireCore

struct WidgetAppearanceTests {
    private func decode(_ json: String) throws -> WidgetInstance {
        try JSONDecoder().decode(WidgetInstance.self, from: Data(json.utf8))
    }

    @Test func readsWidgetsSavedBeforeLayoutsAndBackgrounds() throws {
        let widget = try decode(#"""
        {"id": "00000000-0000-0000-0000-000000000001", "kind": "clock", "size": "small",
         "position": {"column": 1, "row": 2}, "options": {}}
        """#)
        #expect(widget.variants.isEmpty)
        #expect(widget.background == nil)
    }

    @Test func roundTripsLayoutsAndBackground() throws {
        let widget = WidgetInstance(kind: "nowPlaying", size: .large, position: GridPosition(column: 0, row: 0),
                                    variants: [.large: "cover", .small: "artwork"],
                                    background: WidgetBackground(style: .glass, tint: RGBAColor(red: 1, green: 0.5, blue: 0, opacity: 0.4)))
        let data = try JSONEncoder().encode(widget)
        #expect(try JSONDecoder().decode(WidgetInstance.self, from: data) == widget)
        // Layouts are stored by size name, readable in the file.
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["variants"] as? [String: String] == ["large": "cover", "small": "artwork"])
    }

    @Test func leavesOutWhatIsntSet() throws {
        let data = try JSONEncoder().encode(WidgetInstance(kind: "date", size: .small, position: GridPosition(column: 0, row: 0)))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["variants"] == nil)
        #expect(object["background"] == nil)
    }

    @Test func toleratesSettingsFromANewerVersion() throws {
        let widget = try decode(#"""
        {"id": "00000000-0000-0000-0000-000000000001", "kind": "clock", "size": "small",
         "position": {"column": 0, "row": 0}, "options": {},
         "variants": {"small": "analog", "huge": "poster"},
         "background": {"style": "holographic", "tint": {"red": 2, "green": -1, "blue": 0.5}}}
        """#)
        #expect(widget.variants == [.small: "analog"])
        #expect(widget.background?.style == .frosted)
        #expect(widget.background?.tint == RGBAColor(red: 1, green: 0, blue: 0.5, opacity: 1))
    }

    @Test func picksALayoutForTheCurrentSizeOnly() {
        let clock = WidgetInstance(kind: "clock", size: .small, position: GridPosition(column: 0, row: 0))
        var layout = WidgetGrid(columns: 4, rows: 2, widgets: [clock])
        layout.setVariant("analog", for: clock.id)
        layout.resize(clock.id, to: .medium)
        layout.setVariant("digital", for: clock.id)
        #expect(layout.widgets.first?.variants == [.small: "analog", .medium: "digital"])
        layout.setBackground(WidgetBackground(style: .none), for: clock.id)
        #expect(layout.widgets.first?.background?.style == WidgetBackground.Style.none)
    }

    @Test func darkensTextOnlyOnLightBackgrounds() {
        let white = RGBAColor(red: 1, green: 1, blue: 1, opacity: 0.9)
        #expect(WidgetBackground(style: .solid, tint: white).prefersDarkContent)
        #expect(!WidgetBackground(style: .solid, tint: RGBAColor(red: 0.1, green: 0.1, blue: 0.3)).prefersDarkContent)
        // A faint tint over glass still lets the dark blur show, so text stays white.
        #expect(!WidgetBackground(style: .glass, tint: RGBAColor(red: 1, green: 1, blue: 1, opacity: 0.3)).prefersDarkContent)
        #expect(!WidgetBackground(style: .none, tint: white).prefersDarkContent)
        #expect(!WidgetBackground.standard.prefersDarkContent)
    }
}
