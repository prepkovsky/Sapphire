import CoreGraphics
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
         "center": {"x": 0.25, "y": 0.5}}
        """#)
        #expect(widget.variants.isEmpty)
        #expect(widget.background == nil)
    }

    @Test func roundTripsLayoutsAndBackground() throws {
        let widget = WidgetInstance(kind: "nowPlaying", size: .large, center: RelativePoint(x: 0.5, y: 0.5),
                                    variants: [.large: "cover", .small: "artwork"],
                                    background: WidgetBackground(style: .glass, tint: RGBAColor(red: 1, green: 0.5, blue: 0, opacity: 0.4)))
        let data = try JSONEncoder().encode(widget)
        #expect(try JSONDecoder().decode(WidgetInstance.self, from: data) == widget)
        // Layouts are stored by size name, readable in the file.
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["variants"] as? [String: String] == ["large": "cover", "small": "artwork"])
    }

    @Test func leavesOutWhatIsntSet() throws {
        let data = try JSONEncoder().encode(WidgetInstance(kind: "date", size: .small, center: RelativePoint(x: 0.5, y: 0.5)))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["variants"] == nil)
        #expect(object["background"] == nil)
    }

    @Test func toleratesSettingsFromANewerVersion() throws {
        let widget = try decode(#"""
        {"id": "00000000-0000-0000-0000-000000000001", "kind": "clock", "size": "small",
         "center": {"x": 0.5, "y": 0.5}, "options": {},
         "variants": {"small": "analog", "huge": "poster"},
         "background": {"style": "holographic", "tint": {"red": 2, "green": -1, "blue": 0.5}}}
        """#)
        #expect(widget.variants == [.small: "analog"])
        #expect(widget.background?.style == .frosted)
        #expect(widget.background?.tint == RGBAColor(red: 1, green: 0, blue: 0.5, opacity: 1))
    }

    @Test func picksALayoutForTheCurrentSizeOnly() {
        let space = LayoutSpace(size: CGSize(width: 1000, height: 600))
        let clock = WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.2, y: 0.3))
        var layout = SurfaceLayout(widgets: [clock])
        layout.setVariant("analog", for: clock.id)
        layout.resize(clock.id, to: .medium, in: space)
        layout.setVariant("digital", for: clock.id)
        #expect(layout.widgets.first?.variants == [.small: "analog", .medium: "digital"])
        layout.setBackground(WidgetBackground(style: .none), for: clock.id)
        #expect(layout.widgets.first?.background?.style == WidgetBackground.Style.none)
    }

    @Test func neverSavesTheShade() throws {
        let data = try JSONEncoder().encode(WidgetBackground(style: .glass, shade: 0.65))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["shade"] == nil)
        #expect(try JSONDecoder().decode(WidgetBackground.self, from: data).shade == 0)
    }

    @Test func savesMonochromeOnlyWhenOn() throws {
        var widget = WidgetInstance(kind: "date", size: .small, center: RelativePoint(x: 0.5, y: 0.5))
        let plainData = try JSONEncoder().encode(widget)
        let plain = try #require(try JSONSerialization.jsonObject(with: plainData) as? [String: Any])
        #expect(plain["monochrome"] == nil)
        widget.isMonochrome = true
        let data = try JSONEncoder().encode(widget)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["monochrome"] as? Bool == true)
        #expect(try JSONDecoder().decode(WidgetInstance.self, from: data).isMonochrome)
    }

    @Test func turnsEveryWidgetMonochromeAtOnce() {
        let clock = WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.2, y: 0.3))
        let date = WidgetInstance(kind: "date", size: .small, center: RelativePoint(x: 0.6, y: 0.3))
        var layout = SurfaceLayout(widgets: [clock, date])
        layout.setMonochrome(true, for: date.id)
        #expect(layout.widgets.map(\.isMonochrome) == [false, true])
        layout.setMonochrome(true)
        #expect(layout.widgets.allSatisfy { $0.isMonochrome })
        layout.setMonochrome(false)
        #expect(!layout.widgets.contains { $0.isMonochrome })
    }

    @Test func monochromeSwapsTheTintForBlack() {
        let orange = RGBAColor(red: 1, green: 0.5, blue: 0, opacity: 0.4)
        // Glass keeps its style, so it stays a little see-through, under black instead of the orange tint.
        let glass = WidgetBackground(style: .clear, tint: orange)
        #expect(glass.drawn(monochrome: true) == WidgetBackground(style: .clear, shade: WidgetBackground.monochromeShade))
        #expect(glass.drawn(monochrome: false) == glass)
        #expect(WidgetBackground.standard.drawn(monochrome: true).shade == WidgetBackground.monochromeShade)
        // Under black, even a light tint keeps the text white.
        #expect(!WidgetBackground(style: .glass, tint: RGBAColor(red: 1, green: 1, blue: 1, opacity: 0.9), shade: 0.65).prefersDarkContent)
        let cream = WidgetBackground(style: .solid, tint: RGBAColor(red: 0.96, green: 0.94, blue: 0.9))
        #expect(cream.prefersDarkContent)
        #expect(cream.drawn(monochrome: true) == WidgetBackground(style: .solid, tint: WidgetBackground.defaultSolidColor))
        #expect(!cream.drawn(monochrome: true).prefersDarkContent)
        #expect(WidgetBackground(style: .none, tint: orange).drawn(monochrome: true).tint == nil)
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
