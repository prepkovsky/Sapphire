import Foundation

/// Everything in `layouts.json`: one layout per surface, shown on every display.
public struct LayoutDocument: Hashable, Codable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var lockScreen: GridLayout
    public var desktop: GridLayout

    public init(lockScreen: GridLayout, desktop: GridLayout) {
        schemaVersion = Self.currentSchemaVersion
        self.lockScreen = lockScreen
        self.desktop = desktop
    }

    public subscript(surface: Surface) -> GridLayout {
        get {
            switch surface {
            case .lockScreen: lockScreen
            case .desktop: desktop
            }
        }
        set {
            switch surface {
            case .lockScreen: lockScreen = newValue
            case .desktop: desktop = newValue
            }
        }
    }
}

/// Reads and writes `layouts.json`. Plain files, so people can back them up, read them and share them.
public struct LayoutStore: Sendable {
    public enum LoadResult: Sendable {
        case loaded(LayoutDocument)
        /// No file yet: start from the defaults.
        case missing
        /// Written by a newer Sapphire. Use the defaults and never save over it, or going back a version
        /// would wipe the user's layout.
        case newerVersion(Int)
        /// Not a layout file Sapphire can read. Move it aside before saving a new one.
        case unreadable(String)
    }

    public let fileURL: URL

    public init(directory: URL) {
        fileURL = directory.appending(path: "layouts.json")
    }

    /// `~/Library/Application Support/Sapphire/layouts.json`
    public static var standard: LayoutStore {
        LayoutStore(directory: URL.applicationSupportDirectory.appending(path: "Sapphire"))
    }

    public func load() -> LoadResult {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return .missing
        } catch {
            return .unreadable(String(describing: error))
        }
        do {
            let version = try JSONDecoder().decode(VersionHeader.self, from: data).schemaVersion
            guard version <= LayoutDocument.currentSchemaVersion else { return .newerVersion(version) }
            // Migrations from older versions go here, once there are any.
            return .loaded(try JSONDecoder().decode(LayoutDocument.self, from: data))
        } catch {
            return .unreadable(String(describing: error))
        }
    }

    public func save(_ document: LayoutDocument) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(document).write(to: fileURL, options: .atomic)
    }

    /// Renames an unreadable file to `layouts.unreadable-<date>.json`, so it's kept but no longer in the way.
    /// Returns where it went.
    @discardableResult
    public func moveAside(now: Date = .now) throws -> URL {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime]
        formatter.timeZone = .current
        let stamp = formatter.string(from: now)
        let destination = fileURL.deletingLastPathComponent().appending(path: "layouts.unreadable-\(stamp).json")
        try FileManager.default.moveItem(at: fileURL, to: destination)
        return destination
    }

    private struct VersionHeader: Decodable {
        let schemaVersion: Int
    }
}
