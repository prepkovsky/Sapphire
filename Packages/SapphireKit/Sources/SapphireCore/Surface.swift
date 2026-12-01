/// Where a widget is shown.
public enum Surface: String, Codable, CaseIterable, Sendable {
    case lockScreen
    case desktop
    /// Above other windows, like a mini player.
    case floating
}
