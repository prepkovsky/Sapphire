import Foundation
import SapphireCore

/// The note pinned to the island (`NoteIsland`). Unpinned, it's kept, to pin again; deleted, it's gone.
public struct PinnedNote: Codable, Equatable, Sendable {
    public var text: String
    /// Whether it's on the island now.
    public var isPinned: Bool

    public init(text: String, isPinned: Bool = true) {
        self.text = text
        self.isPinned = isPinned
    }

    /// What's kept of a note as it was written: no blank lines or spaces around it, and nothing for an empty one.
    public static func text(from draft: String) -> String? {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private enum CodingKeys: String, CodingKey { case text, isPinned }

    /// Anything missing takes the standard value, as in themes and widget options.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = container.value(.text, default: "")
        isPinned = container.value(.isPinned, default: true)
    }
}
