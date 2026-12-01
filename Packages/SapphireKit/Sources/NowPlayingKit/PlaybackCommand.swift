public enum PlaybackCommand: String, Codable, CaseIterable, Sendable {
    case play
    case pause
    case togglePlayPause
    case nextTrack
    case previousTrack
}
