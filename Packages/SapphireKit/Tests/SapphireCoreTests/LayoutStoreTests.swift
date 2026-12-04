import CoreGraphics
import Foundation
import Testing
@testable import SapphireCore

struct JSONValueTests {
    private struct ClockOptions: Codable, Equatable {
        var showsSeconds: Bool
        var format: String
        var scale: Double
    }

    @Test func roundTripsAWidgetsOptions() throws {
        let options = ClockOptions(showsSeconds: true, format: "24h", scale: 1.5)
        let value = try JSONValue(encoding: options)
        #expect(value == .object(["showsSeconds": .bool(true), "format": .string("24h"), "scale": .number(1.5)]))
        #expect(try value.decode(ClockOptions.self) == options)
    }

    @Test func keepsBoolsAndNumbersApart() throws {
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(#"[true, 1, 0, null, "1", {"a": []}]"#.utf8))
        #expect(value == .array([.bool(true), .number(1), .number(0), .null, .string("1"), .object(["a": .array([])])]))
    }

    @Test func failsToDecodeTheWrongType() {
        #expect(throws: (any Error).self) { try JSONValue.string("yes").decode(ClockOptions.self) }
    }
}

struct LayoutStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "SapphireTests-\(UUID().uuidString)")
    private var store: LayoutStore { LayoutStore(directory: directory) }

    private let document = LayoutDocument(
        lockScreen: SurfaceLayout(widgets: [
            WidgetInstance(kind: "nowPlaying", size: .medium, center: RelativePoint(x: 0.25, y: 0.5)),
        ]),
        desktop: SurfaceLayout()
    )
    private let screen = CGSize(width: 1470, height: 956)

    @Test func reportsAMissingFile() {
        guard case .missing = store.load(screenSize: screen) else { Issue.record("expected .missing"); return }
    }

    @Test func savesAndLoads() throws {
        try store.save(document)
        guard case .loaded(let loaded) = store.load(screenSize: screen) else { Issue.record("expected .loaded"); return }
        #expect(loaded == document)
        #expect(loaded.schemaVersion == LayoutDocument.currentSchemaVersion)
    }

    @Test func refusesAFileFromANewerVersion() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(#"{"schemaVersion": 99, "somethingNew": true}"#.utf8).write(to: store.fileURL)
        guard case .newerVersion(99) = store.load(screenSize: screen) else { Issue.record("expected .newerVersion(99)"); return }
    }

    @Test func reportsAnUnreadableFile() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.fileURL)
        guard case .unreadable = store.load(screenSize: screen) else { Issue.record("expected .unreadable"); return }
    }

    @Test func movesAnUnreadableFileAside() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.fileURL)
        let destination = try store.moveAside()
        #expect(destination.lastPathComponent.hasPrefix("layouts.unreadable-"))
        #expect(FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)))
        guard case .missing = store.load(screenSize: screen) else { Issue.record("expected .missing after moving aside"); return }
    }

    @Test func readsAndWritesEachSurface() {
        var copy = document
        #expect(copy[.lockScreen].widgets.count == 1)
        copy[.desktop] = DefaultLayouts.desktop
        #expect(copy.desktop.widgets.count == 4)
    }

    /// A version 1 file as yesterday's Sapphire wrote it: a 6 x 4 grid, with Now Playing medium in column 2, row 2.
    private let gridFile = #"""
    {"schemaVersion": 1,
     "lockScreen": {"columns": 6, "rows": 4, "widgets": [
       {"id": "00000000-0000-0000-0000-000000000001", "kind": "nowPlaying", "size": "medium",
        "position": {"column": 2, "row": 2}, "options": {"showsLyrics": true},
        "variants": {"medium": "glow"}, "background": {"style": "clear"}}]},
     "desktop": {"columns": 7, "rows": 4, "widgets": []}}
    """#

    @Test func upgradesAGridLayoutToTheSameSpot() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(gridFile.utf8).write(to: store.fileURL)
        guard case .upgraded(let upgraded, from: 1) = store.load(screenSize: screen) else {
            Issue.record("expected .upgraded from 1"); return
        }
        #expect(upgraded.schemaVersion == LayoutDocument.currentSchemaVersion)
        let widget = try #require(upgraded.lockScreen.widgets.first)
        // Where the grid put it on a 14-inch MacBook: 167 + 2 x 192 across, 102 + 2 x 192 down.
        #expect(LayoutSpace(size: screen).frame(of: widget) == CGRect(x: 551, y: 486, width: 368, height: 176))
        #expect(widget.options == .object(["showsLyrics": .bool(true)]))
        #expect(widget.variants == [.medium: "glow"])
        // Its only widget's background is what the surface's widgets share, so it becomes the theme.
        #expect(upgraded.lockScreen.theme.background.style == .clear)
        #expect(widget.background == nil)
    }

    /// A version 2 file, from before themes: a look set for all widgets at once was saved on each of them.
    private let freeFile = #"""
    {"schemaVersion": 2,
     "lockScreen": {"widgets": [
       {"id": "00000000-0000-0000-0000-000000000001", "kind": "nowPlaying", "size": "medium",
        "center": {"x": 0.5, "y": 0.5}, "background": {"style": "clear"}, "font": "serif", "monochrome": true}]},
     "desktop": {"widgets": [
       {"id": "00000000-0000-0000-0000-000000000002", "kind": "clock", "size": "small",
        "center": {"x": 0.2, "y": 0.3}, "font": "serif"},
       {"id": "00000000-0000-0000-0000-000000000003", "kind": "date", "size": "small",
        "center": {"x": 0.6, "y": 0.3}, "font": "serif", "monochrome": true,
        "background": {"style": "solid", "tint": {"red": 1, "green": 0, "blue": 0}}}]}}
    """#

    @Test func upgradesWhatWidgetsShareIntoTheTheme() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(freeFile.utf8).write(to: store.fileURL)
        guard case .upgraded(let upgraded, from: 2) = store.load(screenSize: screen) else {
            Issue.record("expected .upgraded from 2"); return
        }
        #expect(upgraded.schemaVersion == LayoutDocument.currentSchemaVersion)
        #expect(upgraded.lockScreen.theme == Theme(background: WidgetBackground(style: .clear), font: .serif, isMonochrome: true))
        #expect(!upgraded.lockScreen.widgets[0].hasOwnAppearance)
        // On the desktop only the font is shared. The rest stays with each widget, and looks as it did.
        let desktop = upgraded.desktop
        #expect(desktop.theme == Theme(font: .serif))
        #expect(desktop.widgets.map(\.font) == [nil, nil])
        #expect(desktop.widgets.map(\.isMonochrome) == [nil, true])
        #expect(desktop.widgets.map { desktop.theme.appearance(of: $0).isMonochrome } == [false, true])
        #expect(desktop.widgets[1].background?.style == .solid)
        #expect(desktop.theme.appearance(of: desktop.widgets[0]).background == .standard)
        // Saved and read again, it's the current version as it is.
        try store.save(upgraded)
        guard case .loaded(let loaded) = store.load(screenSize: screen) else { Issue.record("expected .loaded"); return }
        #expect(loaded == upgraded)
    }

    @Test func upgradesAThemedFileWithoutTouchingItsThemes() throws {
        // Every widget follows the theme, which a version 2 file's upgrade would read as all of them sharing
        // the standard font.
        let file = #"""
        {"schemaVersion": 3,
         "lockScreen": {"theme": {"font": "serif", "cornerRadius": 30},
                        "widgets": [{"id": "00000000-0000-0000-0000-000000000001", "kind": "clock", "size": "small",
                                     "center": {"x": 0.5, "y": 0.5}}]},
         "desktop": {"widgets": []}}
        """#
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(file.utf8).write(to: store.fileURL)
        guard case .upgraded(let upgraded, from: 3) = store.load(screenSize: screen) else {
            Issue.record("expected .upgraded from 3"); return
        }
        #expect(upgraded.lockScreen.theme == Theme(cornerRadius: 30, font: .serif))
        #expect(upgraded.displays.isEmpty)
    }

    @Test func savesDisplaysOfTheirOwn() throws {
        var withDisplays = document
        let studio = DisplayID(rawValue: "37D8832A-2D66-02CA-B9F7-8F30A301B230")
        withDisplays.giveOwnLayout(to: studio, named: "Studio Display", on: .desktop)
        try store.save(withDisplays)
        guard case .loaded(let loaded) = store.load(screenSize: screen) else { Issue.record("expected .loaded"); return }
        #expect(loaded == withDisplays)
        #expect(loaded.displays.first?.name == "Studio Display")
        // A file with no display of its own leaves the key out.
        try store.save(document)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [String: Any])
        #expect(object["displays"] == nil)
    }

    @Test func backsUpTheOldFileOnce() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(gridFile.utf8).write(to: store.fileURL)
        let backup = try store.backUp(version: 1)
        #expect(backup.lastPathComponent == "layouts.v1-backup.json")
        try store.save(document)
        // A second backup keeps the first, which is the original.
        try store.backUp(version: 1)
        #expect(try String(contentsOf: backup, encoding: .utf8) == gridFile)
    }
}
