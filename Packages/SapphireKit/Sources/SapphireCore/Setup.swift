import Foundation

/// The widgets and themes of the lock screen, the desktop or both, as passed on in a `.sapphiresetup` file. Made and
/// taken in with `SetupSharing` (in SapphireWidgets), which leaves out everything about the person who made it.
public struct Setup: Hashable, Sendable {
    public var name: String
    public var layouts: [Surface: SurfaceLayout]

    public init(name: String, layouts: [Surface: SurfaceLayout]) {
        self.name = name
        self.layouts = layouts
    }

    /// The surfaces it has, lock screen first.
    public var surfaces: [Surface] {
        Surface.allCases.filter { layouts[$0] != nil }
    }
}

/// Reads and writes `.sapphiresetup` files: plain JSON, like `layouts.json`.
public enum SetupFile {
    public static let fileExtension = "sapphiresetup"
    public static let currentSchemaVersion = 1

    public enum ReadError: Error, Equatable {
        /// Made by a newer Sapphire. Unlike a theme, which can only look a little different, a setup's widgets
        /// and options could be got wrong, so it isn't read.
        case newerVersion(Int)
        /// It has neither a lock screen nor a desktop.
        case empty
    }

    public static func encode(_ setup: Setup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(File(schemaVersion: currentSchemaVersion, name: setup.name,
                                       lockScreen: setup.layouts[.lockScreen], desktop: setup.layouts[.desktop]))
    }

    /// The name may be empty, for the file's own name to stand in.
    public static func decode(_ data: Data) throws -> Setup {
        // The version first, so a newer file says so rather than failing on whatever changed.
        let version = try JSONDecoder().decode(Version.self, from: data).schemaVersion
        guard version <= currentSchemaVersion else { throw ReadError.newerVersion(version) }
        let file = try JSONDecoder().decode(File.self, from: data)
        var layouts: [Surface: SurfaceLayout] = [:]
        layouts[.lockScreen] = file.lockScreen
        layouts[.desktop] = file.desktop
        guard !layouts.isEmpty else { throw ReadError.empty }
        return Setup(name: (file.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines), layouts: layouts)
    }

    private struct Version: Decodable {
        var schemaVersion: Int
    }

    private struct File: Codable {
        var schemaVersion: Int
        var name: String?
        var lockScreen: SurfaceLayout?
        var desktop: SurfaceLayout?
    }
}
