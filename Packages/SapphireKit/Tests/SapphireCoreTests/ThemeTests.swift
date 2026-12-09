import CoreGraphics
import Foundation
import Testing
@testable import SapphireCore

struct ThemeTests {
    private let blue = RGBAColor(red: 0, green: 0, blue: 1, opacity: 0.4)

    private func widget(background: WidgetBackground? = nil, cornerRadius: Double? = nil, shadow: Bool? = nil,
                        font: WidgetFont? = nil, monochrome: Bool? = nil, artworkInColor: Bool? = nil) -> WidgetInstance {
        WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.5, y: 0.5),
                       background: background, cornerRadius: cornerRadius, hasShadow: shadow, isMonochrome: monochrome,
                       keepsArtworkInColor: artworkInColor, font: font)
    }

    @Test func widgetsTakeTheThemeUnlessTheyHaveTheirOwn() {
        let theme = Theme(background: WidgetBackground(style: .glass, tint: blue), cornerRadius: 12, hasShadow: true, font: .rounded)
        let plain = theme.appearance(of: widget())
        #expect(plain.background == WidgetBackground(style: .glass, tint: blue))
        #expect(plain.font == .rounded)
        #expect(!plain.isMonochrome)
        #expect(plain.cornerRadius == 12)
        #expect(plain.castsShadow)

        let own = theme.appearance(of: widget(background: WidgetBackground(style: .solid), font: .serif))
        #expect(own.background == WidgetBackground(style: .solid))
        #expect(own.font == .serif)
        // Each part goes its own way: corners and shadow it doesn't set are still the theme's.
        #expect(own.cornerRadius == 12)
        #expect(own.castsShadow)
    }

    @Test func widgetsCanHaveTheirOwnCornersAndShadow() {
        let theme = Theme(cornerRadius: 12, hasShadow: true)
        let square = theme.appearance(of: widget(cornerRadius: 0))
        #expect(square.cornerRadius == 0)
        #expect(square.castsShadow)
        let flat = theme.appearance(of: widget(shadow: false))
        #expect(flat.cornerRadius == 12)
        #expect(!flat.castsShadow)
        #expect(Theme.standard.appearance(of: widget(shadow: true)).castsShadow)
        // Neutral glass always casts one, and no background never does, whatever the widget says.
        #expect(theme.appearance(of: widget(shadow: false, monochrome: true)).castsShadow)
        #expect(!theme.appearance(of: widget(background: WidgetBackground(style: .none), shadow: true)).castsShadow)
    }

    @Test func monochromeFromEitherGivesNeutralGlass() {
        let theme = Theme(background: WidgetBackground(style: .clear, tint: blue), isMonochrome: true)
        let themed = theme.appearance(of: widget())
        #expect(themed.isMonochrome)
        #expect(themed.background.isNeutralGlass)
        // Neutral glass always casts its shadow.
        #expect(themed.castsShadow)
        // A widget kept in colour under a monochrome theme keeps the theme's background.
        let inColour = theme.appearance(of: widget(monochrome: false))
        #expect(!inColour.isMonochrome)
        #expect(inColour.background == theme.background)
        #expect(Theme.standard.appearance(of: widget(monochrome: true)).isMonochrome)
    }

    @Test func coversStayInColourAsTheThemeSaysUnlessTheWidgetSaysOtherwise() {
        let theme = Theme(isMonochrome: true, keepsArtworkInColor: true)
        let themed = theme.appearance(of: widget())
        #expect(themed.isMonochrome)
        #expect(themed.keepsArtworkInColor)
        // The rest is monochrome as ever: neutral glass.
        #expect(themed.background.isNeutralGlass)
        #expect(!theme.appearance(of: widget(artworkInColor: false)).keepsArtworkInColor)
        #expect(!Theme(isMonochrome: true).appearance(of: widget()).keepsArtworkInColor)
        // A widget monochrome on its own takes the theme's choice for its cover until it makes its own.
        let colourTheme = Theme(keepsArtworkInColor: true)
        #expect(colourTheme.appearance(of: widget(monochrome: true)).keepsArtworkInColor)
        #expect(!Theme.standard.appearance(of: widget(monochrome: true)).keepsArtworkInColor)
        #expect(Theme.standard.appearance(of: widget(monochrome: true, artworkInColor: true)).keepsArtworkInColor)
    }

    @Test func cardsWithoutABackgroundCastNoShadow() {
        let theme = Theme(background: WidgetBackground(style: .none), hasShadow: true)
        #expect(!theme.appearance(of: widget()).castsShadow)
        #expect(!Theme.standard.appearance(of: widget()).castsShadow)
    }

    @Test func keepsCornersInRange() {
        var theme = Theme(cornerRadius: 400)
        #expect(theme.cornerRadius == Theme.cornerRadiusRange.upperBound)
        theme.cornerRadius = -3
        #expect(theme.cornerRadius == 0)
        theme.cornerRadius = .nan
        #expect(theme.cornerRadius == Theme.standardCornerRadius)
    }

    @Test func roundTripsAndToleratesNewerThemes() throws {
        let theme = Theme(background: WidgetBackground(style: .frosted, tint: blue, tintSource: .artwork),
                          cornerRadius: 30, hasShadow: true, font: .monospaced, isMonochrome: true, keepsArtworkInColor: true)
        let data = try JSONEncoder().encode(theme)
        #expect(try JSONDecoder().decode(Theme.self, from: data) == theme)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((object["background"] as? [String: Any])?["tintFrom"] as? String == "artwork")
        #expect(object["artworkInColor"] as? Bool == true)
        // Themes from before covers could stay in colour turn them grey, as they did then.
        #expect(try !JSONDecoder().decode(Theme.self, from: Data(#"{"monochrome": true}"#.utf8)).keepsArtworkInColor)

        let future = try JSONDecoder().decode(Theme.self, from: Data(#"""
        {"background": {"style": "hologram", "tintFrom": "heartbeat"}, "font": "handwriting",
         "cornerRadius": 900, "sparkles": true}
        """#.utf8))
        #expect(future.background == WidgetBackground(style: .frosted))
        #expect(future.font == .standard)
        #expect(future.cornerRadius == Theme.cornerRadiusRange.upperBound)
        #expect(try JSONDecoder().decode(Theme.self, from: Data("{}".utf8)) == .standard)
    }

    @Test func savesTheTintSourceOnlyWhenItIsntPicked() throws {
        let picked = try JSONEncoder().encode(WidgetBackground(style: .frosted, tint: blue))
        let object = try #require(try JSONSerialization.jsonObject(with: picked) as? [String: Any])
        #expect(object["tintFrom"] == nil)
    }

    @Test func tintsTakeTheirColourFromWhereTheyFollow() {
        let wallpaper = RGBAColor(red: 0.2, green: 0.4, blue: 0.3)
        let cover = RGBAColor(red: 0.5, green: 0.1, blue: 0.1)
        let fromWallpaper = WidgetBackground(style: .frosted, tint: blue, tintSource: .wallpaper)
        // The colour comes from the wallpaper, the strength stays the tint's.
        #expect(fromWallpaper.withTintColor(wallpaper: wallpaper, artwork: cover).tint == RGBAColor(red: 0.2, green: 0.4, blue: 0.3, opacity: 0.4))
        // Until anything's found, the colour picked.
        #expect(fromWallpaper.withTintColor(wallpaper: nil, artwork: nil) == fromWallpaper)

        let fromArtwork = WidgetBackground(style: .glass, tint: blue, tintSource: .artwork)
        #expect(fromArtwork.withTintColor(wallpaper: wallpaper, artwork: cover).tint?.red == 0.5)
        // With nothing playing, the wallpaper's.
        #expect(fromArtwork.withTintColor(wallpaper: wallpaper, artwork: nil).tint?.green == 0.4)

        // A solid background takes the colour at its own opacity.
        let solid = WidgetBackground(style: .solid, tintSource: .wallpaper).withTintColor(wallpaper: wallpaper, artwork: nil)
        #expect(solid.tint?.opacity == WidgetBackground.defaultSolidColor.opacity)
        // No tint, no colour to take.
        let untinted = WidgetBackground(style: .frosted, tintSource: .wallpaper)
        #expect(untinted.withTintColor(wallpaper: wallpaper, artwork: nil).tint == nil)
    }

    @Test func useThemeForAllClearsWhatWidgetsSetThemselves() {
        var layout = SurfaceLayout(widgets: [widget(background: .standard, font: .serif, monochrome: true),
                                             widget(artworkInColor: true), widget()],
                                   theme: Theme(font: .rounded))
        layout.useThemeForAllWidgets()
        #expect(layout.widgets.allSatisfy { !$0.hasOwnAppearance })
        #expect(layout.theme.font == .rounded)
    }

    @Test func showingALayoutKeepsItsTheme() {
        let theme = Theme(font: .serif)
        let layout = SurfaceLayout(widgets: [widget()], theme: theme)
        #expect(layout.shown(in: LayoutSpace(size: CGSize(width: 1000, height: 600))).theme == theme)
    }

    @Test func builtInThemesHaveDifferentNamesAndLooks() {
        let themes = NamedTheme.builtIn
        #expect(Set(themes.map(\.name)).count == themes.count)
        #expect(Set(themes.map(\.theme)).count == themes.count)
        #expect(themes.first?.theme == .standard)
        // Picking one keeps the font, so none of them sets one.
        #expect(themes.allSatisfy { $0.theme.font == .standard })
    }

    @Test func changesOnlyTheFont() {
        let theme = Theme(background: WidgetBackground(style: .glass), cornerRadius: 10, font: .rounded)
        #expect(theme.withFont(.serif) == Theme(background: WidgetBackground(style: .glass), cornerRadius: 10, font: .serif))
    }
}

struct ThemeStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "SapphireThemeTests-\(UUID().uuidString)")
    private var store: ThemeStore { ThemeStore(directory: directory) }

    @Test func savesLoadsAndReplacesByName() throws {
        #expect(store.load().isEmpty)
        let saved = try store.save(Theme(font: .serif), named: "  Evening ")
        #expect(saved.name == "Evening")
        #expect(saved.fileURL?.lastPathComponent == "Evening.sapphiretheme")
        try store.save(Theme(font: .rounded), named: "Afternoon")
        try store.save(Theme(font: .monospaced), named: "Evening")
        let loaded = store.load()
        #expect(loaded.map(\.name) == ["Afternoon", "Evening"])
        #expect(loaded.last?.theme.font == .monospaced)
    }

    @Test func skipsFilesItCantRead() throws {
        try store.save(.standard, named: "Good")
        try Data("not a theme".utf8).write(to: directory.appending(path: "Broken.sapphiretheme"))
        try Data("{}".utf8).write(to: directory.appending(path: "notes.json"))
        #expect(store.load().map(\.name) == ["Good"])
    }

    @Test func makesNamesSafeForFiles() {
        #expect(ThemeStore.fileName(for: "Night/Day: 2") == "Night-Day- 2.sapphiretheme")
        #expect(ThemeStore.fileName(for: "..hidden") == "hidden.sapphiretheme")
        #expect(ThemeStore.fileName(for: "...") == "Theme.sapphiretheme")
    }

    @Test func writesAVersionedFile() throws {
        let data = try ThemeStore.encode(NamedTheme(name: "Paper", theme: Theme(font: .serif)))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["schemaVersion"] as? Int == ThemeStore.currentSchemaVersion)
        #expect(object["name"] as? String == "Paper")
        #expect(try ThemeStore.decode(data).theme.font == .serif)
    }
}

struct DominantColorTests {
    /// A picture of `side` × `side` pixels, `share` of it in `color` and the rest grey.
    private func pixels(_ color: (UInt8, UInt8, UInt8), share: Double, grey: UInt8 = 128) -> [UInt8] {
        let count = DominantColor.side * DominantColor.side
        let colored = Int(Double(count) * share)
        return (0..<count).flatMap { index in
            index < colored ? [color.0, color.1, color.2, 255] : [grey, grey, grey, 255]
        }
    }

    @Test func findsTheColourThatCoversMost() throws {
        let color = try #require(DominantColor.of(rgba: pixels((30, 80, 220), share: 0.6)))
        #expect(color.blue > 0.8 && color.red < 0.2)
    }

    @Test func prefersAVividColourToMoreGrey() throws {
        let color = try #require(DominantColor.of(rgba: pixels((220, 40, 40), share: 0.3)))
        #expect(color.red > 0.8)
    }

    @Test func staysGreyWhenColourIsASliver() throws {
        let color = try #require(DominantColor.of(rgba: pixels((220, 40, 40), share: 0.05)))
        #expect(color.hsb.saturation < 0.05)
    }

    @Test func skipsSeeThroughPixels() {
        #expect(DominantColor.of(rgba: [UInt8](repeating: 0, count: 64)) == nil)
    }

    @Test func drawsAnImage() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0.1, green: 0.7, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let image = try #require(context.makeImage())
        let color = try #require(DominantColor.of(image))
        #expect(abs(color.green - 0.7) < 0.02)
    }

    @Test func tintsKeepWhiteTextReadable() {
        let sky = RGBAColor(red: 0.6, green: 0.8, blue: 1, opacity: 0.4).asTint
        #expect(sky.hsb.brightness <= 0.55 + 1e-9)
        #expect(sky.opacity == 0.4)
        #expect(abs(sky.hsb.hue - RGBAColor(red: 0.6, green: 0.8, blue: 1).hsb.hue) < 0.01)
        let black = RGBAColor(red: 0, green: 0, blue: 0).asTint
        #expect(black.hsb.brightness >= 0.22 - 1e-9 && black.hsb.saturation == 0)
    }

    @Test func convertsHueAndBack() {
        for color in [RGBAColor(red: 0.9, green: 0.2, blue: 0.1), RGBAColor(red: 0.1, green: 0.5, blue: 0.9),
                      RGBAColor(red: 0.3, green: 0.8, blue: 0.4), RGBAColor(red: 0.5, green: 0.5, blue: 0.5)] {
            let hsb = color.hsb
            let back = RGBAColor(hue: hsb.hue, saturation: hsb.saturation, brightness: hsb.brightness)
            #expect(abs(back.red - color.red) < 1e-9 && abs(back.green - color.green) < 1e-9 && abs(back.blue - color.blue) < 1e-9)
        }
    }
}
