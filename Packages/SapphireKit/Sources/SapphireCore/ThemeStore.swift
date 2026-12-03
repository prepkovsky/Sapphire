import Foundation

/// Saved themes, one `.sapphiretheme` file each in `~/Library/Application Support/Sapphire/themes/`. Plain JSON, so
/// a theme can be passed on as it is.
public struct ThemeStore: Sendable {
    public static let fileExtension = "sapphiretheme"
    public static let currentSchemaVersion = 1

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static var standard: ThemeStore {
        ThemeStore(directory: URL.applicationSupportDirectory.appending(path: "Sapphire/themes"))
    }

    /// Every saved theme that can be read, by name. Files that can't be are left out, and left alone.
    public func load() -> [NamedTheme] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == Self.fileExtension }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url), var theme = try? Self.decode(data) else { return nil }
                theme.fileURL = url
                return theme
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Saves the theme under `name`, replacing one saved under the same name.
    @discardableResult
    public func save(_ theme: Theme, named name: String) throws -> NamedTheme {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: Self.fileName(for: name))
        try Self.encode(NamedTheme(name: name, theme: theme)).write(to: url, options: .atomic)
        return NamedTheme(name: name, theme: theme, fileURL: url)
    }

    /// Adds a theme someone passed on: under its own name, or with a number after it if a theme already has that
    /// name. One already there, built in or saved, under the same name and with the same look, isn't added again.
    @discardableResult
    public func install(_ theme: NamedTheme) throws -> NamedTheme {
        var name = String(theme.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(90))
        if name.isEmpty { name = "Theme" }
        let existing = NamedTheme.builtIn + load()
        if let same = existing.first(where: { $0.name == name && $0.theme == theme.theme }) { return same }
        let taken = Set(existing.map { $0.name.lowercased() })
        var candidate = name
        var number = 2
        while taken.contains(candidate.lowercased())
                || FileManager.default.fileExists(atPath: directory.appending(path: Self.fileName(for: candidate)).path(percentEncoded: false)) {
            candidate = "\(name) \(number)"
            number += 1
        }
        return try save(theme.theme, named: candidate)
    }

    /// Moves a saved theme's file to the Trash, so it can be put back.
    public func delete(_ theme: NamedTheme) throws {
        guard let url = theme.fileURL else { return }
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    public static func encode(_ theme: NamedTheme) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(ThemeFile(schemaVersion: currentSchemaVersion, name: theme.name, theme: theme.theme))
    }

    /// Reads a theme file. One from a newer Sapphire loads too, with what this version knows of it: a theme is only
    /// a look, so the worst it can do is look a little different.
    public static func decode(_ data: Data) throws -> NamedTheme {
        let file = try JSONDecoder().decode(ThemeFile.self, from: data)
        return NamedTheme(name: file.name, theme: file.theme)
    }

    /// The name, made safe for a file name: no slashes or colons, and not hidden.
    static func fileName(for name: String) -> String {
        var safe = name.map { "/:\\".contains($0) ? "-" : String($0) }.joined()
        while safe.hasPrefix(".") { safe.removeFirst() }
        safe = String(safe.prefix(100)).trimmingCharacters(in: .whitespaces)
        return (safe.isEmpty ? "Theme" : safe) + "." + fileExtension
    }

    private struct ThemeFile: Codable {
        var schemaVersion: Int
        var name: String
        var theme: Theme
    }
}
