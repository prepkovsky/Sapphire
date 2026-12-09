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
        let data = try JSONEncoder().encode(WidgetBackground(style: .glass, isNeutralGlass: true))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["isNeutralGlass"] == nil)
        #expect(try JSONDecoder().decode(WidgetBackground.self, from: data).isNeutralGlass == false)
    }

    @Test func savesMonochromeOnlyWhenTheWidgetHasItsOwn() throws {
        var widget = WidgetInstance(kind: "date", size: .small, center: RelativePoint(x: 0.5, y: 0.5))
        let plainData = try JSONEncoder().encode(widget)
        let plain = try #require(try JSONSerialization.jsonObject(with: plainData) as? [String: Any])
        #expect(plain["monochrome"] == nil)
        // Off is saved too, for a widget kept in colour under a monochrome theme.
        for value in [true, false] {
            widget.isMonochrome = value
            let data = try JSONEncoder().encode(widget)
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object["monochrome"] as? Bool == value)
            #expect(try JSONDecoder().decode(WidgetInstance.self, from: data).isMonochrome == value)
        }
    }

    @Test func savesTheCoversColourOnlyWhenTheWidgetHasItsOwn() throws {
        var widget = WidgetInstance(kind: "nowPlaying", size: .medium, center: RelativePoint(x: 0.5, y: 0.5))
        let plain = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(widget)) as? [String: Any])
        #expect(plain["artworkInColor"] == nil)
        #expect(!widget.hasOwnAppearance)
        for value in [true, false] {
            widget.keepsArtworkInColor = value
            let data = try JSONEncoder().encode(widget)
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object["artworkInColor"] as? Bool == value)
            #expect(try JSONDecoder().decode(WidgetInstance.self, from: data).keepsArtworkInColor == value)
            #expect(widget.hasOwnAppearance)
        }
    }

    @Test func savesTheFontOnlyWhenPicked() throws {
        var widget = WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.5, y: 0.5))
        let plain = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(widget)) as? [String: Any])
        #expect(plain["font"] == nil)
        widget.font = .standard
        let standard = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(widget)) as? [String: Any])
        #expect(standard["font"] as? String == "standard")
        widget.font = .serif
        let data = try JSONEncoder().encode(widget)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["font"] as? String == "serif")
        #expect(try JSONDecoder().decode(WidgetInstance.self, from: data).font == .serif)
        // One a newer version added is drawn as the theme's, and the rest of the widget still loads.
        var future = object
        future["font"] = "fromTheFuture"
        let loaded = try JSONDecoder().decode(WidgetInstance.self, from: JSONSerialization.data(withJSONObject: future))
        #expect(loaded.font == nil)
        #expect(loaded.kind == "clock")
    }

    @Test func savesCornersAndShadowOnlyWhenTheWidgetHasItsOwn() throws {
        var widget = WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.5, y: 0.5))
        let plain = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(widget)) as? [String: Any])
        #expect(plain["cornerRadius"] == nil)
        #expect(plain["shadow"] == nil)
        #expect(!widget.hasOwnAppearance)
        // Square corners and no shadow are saved too, under a theme that has them.
        widget.cornerRadius = 0
        widget.hasShadow = false
        #expect(widget.hasOwnAppearance)
        let data = try JSONEncoder().encode(widget)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["cornerRadius"] as? Double == 0)
        #expect(object["shadow"] as? Bool == false)
        #expect(try JSONDecoder().decode(WidgetInstance.self, from: data) == widget)
    }

    @Test func keepsAWidgetsCornersInRange() throws {
        var widget = WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.5, y: 0.5), cornerRadius: 400)
        #expect(widget.cornerRadius == Theme.cornerRadiusRange.upperBound)
        widget.cornerRadius = -3
        #expect(widget.cornerRadius == 0)
        widget.cornerRadius = nil
        #expect(widget.cornerRadius == nil)
        // A file edited by hand.
        let edited = try decode(#"""
        {"id": "00000000-0000-0000-0000-000000000001", "kind": "clock", "size": "small",
         "center": {"x": 0.5, "y": 0.5}, "cornerRadius": 90}
        """#)
        #expect(edited.cornerRadius == Theme.cornerRadiusRange.upperBound)
    }

    @Test func useThemeForAllWidgetsClearsEveryPartOfTheirOwnLook() {
        let clock = WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.2, y: 0.3),
                                   background: WidgetBackground(style: .solid), cornerRadius: 4, hasShadow: true,
                                   isMonochrome: true, font: .serif)
        let date = WidgetInstance(kind: "date", size: .small, center: RelativePoint(x: 0.6, y: 0.3), cornerRadius: 40)
        var layout = SurfaceLayout(widgets: [clock, date])
        layout.setShadow(false, for: date.id)
        #expect(layout.widgets.map(\.hasShadow) == [true, false])
        layout.setCornerRadius(nil, for: clock.id)
        #expect(layout.widgets.map(\.cornerRadius) == [nil, 40])
        layout.useThemeForAllWidgets()
        #expect(layout.widgets.allSatisfy { !$0.hasOwnAppearance })
    }

    @Test func monochromeSwapsTheBackgroundForNeutralGlass() {
        let orange = RGBAColor(red: 1, green: 0.5, blue: 0, opacity: 0.4)
        let glass = WidgetBackground(style: .clear, tint: orange)
        let drawn = glass.drawn(monochrome: true)
        #expect(drawn.isNeutralGlass)
        #expect(drawn.tint == nil)
        #expect(glass.drawn(monochrome: false) == glass)
        #expect(WidgetBackground.standard.drawn(monochrome: true).isNeutralGlass)
        // A light solid colour has dark text; as neutral glass, the text is white.
        let cream = WidgetBackground(style: .solid, tint: RGBAColor(red: 0.96, green: 0.94, blue: 0.9))
        #expect(cream.prefersDarkContent)
        #expect(cream.drawn(monochrome: true).isNeutralGlass)
        #expect(!cream.drawn(monochrome: true).prefersDarkContent)
        // No background stays no background.
        #expect(!WidgetBackground(style: .none).drawn(monochrome: true).isNeutralGlass)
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
