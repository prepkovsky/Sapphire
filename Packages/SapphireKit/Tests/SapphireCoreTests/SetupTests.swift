import Foundation
import Testing
@testable import SapphireCore

struct SetupFileTests {
    private let clock = WidgetInstance(kind: "clock", size: .small, center: RelativePoint(x: 0.3, y: 0.4))
    private let note = WidgetInstance(kind: "note", size: .medium, center: RelativePoint(x: 0.7, y: 0.6), font: .serif)

    @Test func readsBackWhatItWrites() throws {
        let setup = Setup(name: "Dusk", layouts: [
            .lockScreen: SurfaceLayout(widgets: [clock], theme: Theme(cornerRadius: 30, font: .rounded)),
            .desktop: SurfaceLayout(widgets: [clock, note], theme: .standard),
        ])
        #expect(try SetupFile.decode(SetupFile.encode(setup)) == setup)
    }

    @Test func mayHaveOneSurface() throws {
        let setup = Setup(name: "Desk", layouts: [.desktop: SurfaceLayout(widgets: [note])])
        let read = try SetupFile.decode(SetupFile.encode(setup))
        #expect(read.surfaces == [.desktop])
    }

    @Test func refusesOneFromANewerSapphire() {
        let json = #"{"schemaVersion": 2, "name": "Later", "everything": "different"}"#
        #expect(throws: SetupFile.ReadError.newerVersion(2)) { try SetupFile.decode(Data(json.utf8)) }
    }

    @Test func refusesOneWithNoSurfaces() {
        let json = #"{"schemaVersion": 1, "name": "Nothing"}"#
        #expect(throws: SetupFile.ReadError.empty) { try SetupFile.decode(Data(json.utf8)) }
    }

    @Test func leavesTheNameToTheFileWhenItHasNone() throws {
        let json = #"{"schemaVersion": 1, "desktop": {"widgets": []}}"#
        let setup = try SetupFile.decode(Data(json.utf8))
        #expect(setup.name.isEmpty)
        #expect(setup.layouts[.desktop]?.theme == .standard)
    }

    @Test func refusesWhatIsntASetup() {
        #expect(throws: (any Error).self) { try SetupFile.decode(Data("not a setup".utf8)) }
        #expect(throws: (any Error).self) { try SetupFile.decode(Data(#"{"name": "No version"}"#.utf8)) }
    }
}

struct ThemeInstallTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "SapphireThemeInstallTests-\(UUID().uuidString)")
    private var store: ThemeStore { ThemeStore(directory: directory) }

    @Test func numbersANameThatsTaken() throws {
        let dusk = try store.install(NamedTheme(name: " Dusk ", theme: Theme(cornerRadius: 30)))
        #expect(dusk.name == "Dusk")
        let other = try store.install(NamedTheme(name: "Dusk", theme: Theme(cornerRadius: 10)))
        #expect(other.name == "Dusk 2")
        let third = try store.install(NamedTheme(name: "dusk", theme: Theme(cornerRadius: 12)))
        #expect(third.name == "dusk 3")
        #expect(store.load().count == 3)
    }

    @Test func doesntAddTheSameThemeTwice() throws {
        let theme = NamedTheme(name: "Dusk", theme: Theme(cornerRadius: 30))
        try store.install(theme)
        let again = try store.install(theme)
        #expect(again.name == "Dusk")
        #expect(store.load().count == 1)
    }

    @Test func knowsTheBuiltInThemes() throws {
        let frosted = try #require(NamedTheme.builtIn.first { $0.name == "Frosted" })
        let same = try store.install(frosted)
        #expect(same.fileURL == nil)
        #expect(store.load().isEmpty)
        let changed = try store.install(NamedTheme(name: "Frosted", theme: Theme(cornerRadius: 2)))
        #expect(changed.name == "Frosted 2")
    }
}
