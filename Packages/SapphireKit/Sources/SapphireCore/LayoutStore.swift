import CoreGraphics
import Foundation

/// Everything in `layouts.json`: one layout per surface, with its theme, shown on every display that has no widgets
/// of its own there (see `DisplayLayout`).
///
/// Version 1 placed widgets on a grid of cells; version 2 places them freely; version 3 adds a theme to each surface;
/// version 4 adds displays with their own widgets, which an older version would drop on saving. Older files are
/// converted on load.
public struct LayoutDocument: Hashable, Sendable {
    public static let currentSchemaVersion = 4

    public var schemaVersion: Int
    /// The layouts every display shares.
    public var lockScreen: SurfaceLayout
    public var desktop: SurfaceLayout
    /// Displays with widgets of their own, kept while they aren't connected, for when they are again.
    public var displays: [DisplayLayout]

    public init(lockScreen: SurfaceLayout, desktop: SurfaceLayout, displays: [DisplayLayout] = []) {
        schemaVersion = Self.currentSchemaVersion
        self.lockScreen = lockScreen
        self.desktop = desktop
        self.displays = displays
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

extension LayoutDocument: Codable {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, lockScreen, desktop, displays
    }

    /// Files from before version 4 have no displays of their own.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        lockScreen = try container.decode(SurfaceLayout.self, forKey: .lockScreen)
        desktop = try container.decode(SurfaceLayout.self, forKey: .desktop)
        displays = try container.decodeIfPresent([DisplayLayout].self, forKey: .displays) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(lockScreen, forKey: .lockScreen)
        try container.encode(desktop, forKey: .desktop)
        if !displays.isEmpty { try container.encode(displays, forKey: .displays) }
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
            // Only files from before themes: in a later one, what every widget shares is already the theme's.
            if version < 3 {
                for surface in Surface.allCases { document[surface].moveSharedAppearanceIntoTheme() }
            }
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
