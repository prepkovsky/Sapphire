import Foundation

/// What's playing right now, as reported by a `NowPlayingSource`.
public struct NowPlayingSnapshot: Equatable, Sendable {
    public var title: String
    public var artist: String?
    public var album: String?
    public var artworkData: Data?
    public var duration: TimeInterval?
    public var elapsed: TimeInterval?
    /// When `elapsed` was measured. Sources only report position changes, so the UI extrapolates from here.
    public var sampledAt: Date
    /// 0 when paused, 1 at normal speed.
    public var playbackRate: Double
    /// The app that's playing, such as `com.spotify.client` or `com.google.Chrome`.
    public var sourceBundleID: String?
    public var supportedCommands: Set<PlaybackCommand>
    /// Whether the player accepts a new position, so the progress bar can be dragged. Netflix doesn't.
    public var canSeek: Bool
    /// Audio or video, when the player says. Many don't.
    public var mediaType: MediaType?
    /// The player's ID for what it's playing (MediaRemote's content item), when it gives one. Not a track ID:
    /// Spotify sometimes makes a new one partway through the same song.
    public var itemID: String?

    public enum MediaType: Sendable {
        case audio, video
    }

    public init(
        title: String,
        artist: String? = nil,
        album: String? = nil,
        artworkData: Data? = nil,
        duration: TimeInterval? = nil,
        elapsed: TimeInterval? = nil,
        sampledAt: Date = .now,
        playbackRate: Double = 0,
        sourceBundleID: String? = nil,
        supportedCommands: Set<PlaybackCommand> = [],
        canSeek: Bool = false,
        mediaType: MediaType? = nil,
        itemID: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkData = artworkData
        self.duration = duration
        self.elapsed = elapsed
        self.sampledAt = sampledAt
        self.playbackRate = playbackRate
        self.sourceBundleID = sourceBundleID
        self.supportedCommands = supportedCommands
        self.canSeek = canSeek
        self.mediaType = mediaType
        self.itemID = itemID
    }

    public var isPlaying: Bool { playbackRate > 0 }

    /// Whether this looks like a song, as far as players tell: not something the player calls a video, not from an
    /// app for podcasts, audiobooks or TV, and with an artist and an album. Players don't say "music" as such, but
    /// music apps always send an album, where a video in a browser has none (YouTube's channel is its artist) and
    /// Netflix sends only a title.
    public var isMusic: Bool {
        guard mediaType != .video, !(sourceBundleID.map(Self.nonMusicApps.contains) ?? false) else { return false }
        return !(artist ?? "").isEmpty && !(album ?? "").isEmpty
    }

    /// Apps that play something other than music, with an artist and album of sorts: Podcasts, Books (audiobooks)
    /// and TV.
    static let nonMusicApps: Set<String> = ["com.apple.podcasts", "com.apple.iBooksX", "com.apple.TV"]

    /// The playback position at `date`, extrapolated from the last sample so nothing has to poll.
    /// Kept within `0...duration`; open-ended when there's no duration (live streams).
    public func elapsed(at date: Date) -> TimeInterval? {
        guard let elapsed else { return nil }
        let position = max(0, elapsed + date.timeIntervalSince(sampledAt) * playbackRate)
        guard let duration, duration > 0 else { return position }
        return min(position, duration)
    }
}
