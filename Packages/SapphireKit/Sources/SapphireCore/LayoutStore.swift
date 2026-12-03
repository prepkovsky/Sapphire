import CoreGraphics
import Foundation

/// Everything in `layouts.json`: one layout per surface, shown on every display, each with its theme.
///
/// Version 1 placed widgets on a grid of cells; version 2 places them freely; version 3 adds a theme to each surface.
/// Older files are converted on load.
public struct LayoutDocument: Hashable, Codable, Sendable {
    public static let currentSchemaVersion = 3

    public var schemaVersion: Int
    public var lockScreen: SurfaceLayout
    public var desktop: SurfaceLayout

    public init(lockScreen: SurfaceLayout, desktop: SurfaceLayout) {
        schemaVersion = Self.currentSchemaVersion
        self.lockScreen = lockScreen
        self.desktop = desktop
    }

    public subscript(surface: Surface) -> SurfaceLayout {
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
        /// Converted from an older version. Keep a copy of the old file (`backUp(version:)`) before saving over it.
        case upgraded(LayoutDocument, from: Int)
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

    /// `screenSize` is the main display's, which version 1's grid positions are worked out on.
    public func load(screenSize: CGSize) -> LoadResult {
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
            guard version < LayoutDocument.currentSchemaVersion else {
                return .loaded(try JSONDecoder().decode(LayoutDocument.self, from: data))
            }
            var document = version == 1
                ? try JSONDecoder().decode(GridLayoutDocument.self, from: data).converted(screenSize: screenSize)
                : try JSONDecoder().decode(LayoutDocument.self, from: data)
            document.schemaVersion = LayoutDocument.currentSchemaVersion
            for surface in Surface.allCases { document[surface].moveSharedAppearanceIntoTheme() }
            return .upgraded(document, from: version)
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

    /// Copies the file as it is to `layouts.v<version>-backup.json`, before an upgrade saves over it. An existing
    /// backup of that version is kept: it's the older one.
    @discardableResult
    public func backUp(version: Int) throws -> URL {
        let destination = fileURL.deletingLastPathComponent().appending(path: "layouts.v\(version)-backup.json")
        if !FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
            try FileManager.default.copyItem(at: fileURL, to: destination)
        }
        return destination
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
