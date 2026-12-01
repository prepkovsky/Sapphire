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
        lockScreen: GridLayout(columns: 8, rows: 5, widgets: [
            WidgetInstance(kind: "nowPlaying", size: .medium, position: GridPosition(column: 3, row: 3)),
        ]),
        desktop: GridLayout(columns: 8, rows: 5)
    )

    @Test func reportsAMissingFile() {
        guard case .missing = store.load() else { Issue.record("expected .missing"); return }
    }

    @Test func savesAndLoads() throws {
        try store.save(document)
        guard case .loaded(let loaded) = store.load() else { Issue.record("expected .loaded"); return }
        #expect(loaded == document)
        #expect(loaded.schemaVersion == LayoutDocument.currentSchemaVersion)
    }

    @Test func refusesAFileFromANewerVersion() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(#"{"schemaVersion": 99, "somethingNew": true}"#.utf8).write(to: store.fileURL)
        guard case .newerVersion(99) = store.load() else { Issue.record("expected .newerVersion(99)"); return }
    }

    @Test func reportsAnUnreadableFile() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.fileURL)
        guard case .unreadable = store.load() else { Issue.record("expected .unreadable"); return }
    }

    @Test func movesAnUnreadableFileAside() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.fileURL)
        let destination = try store.moveAside()
        #expect(destination.lastPathComponent.hasPrefix("layouts.unreadable-"))
        #expect(FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)))
        guard case .missing = store.load() else { Issue.record("expected .missing after moving aside"); return }
    }

    @Test func readsAndWritesEachSurface() {
        var copy = document
        #expect(copy[.lockScreen].widgets.count == 1)
        copy[.desktop] = GridLayout(columns: 2, rows: 2)
        #expect(copy.desktop.columns == 2)
    }
}
