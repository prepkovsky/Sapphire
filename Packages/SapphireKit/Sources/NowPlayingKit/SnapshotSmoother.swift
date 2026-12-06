import Foundation

/// Evens out what players report, so widgets don't flicker.
///
/// Some players drop fields for a moment while the track hasn't changed: YouTube in Zen loses its duration, position
/// and artwork every few seconds, and stops reporting a position after every seek. While the track stays the same,
/// missing fields are filled in from the last update, with the position extrapolated.
///
/// Spotify also sometimes starts a new item partway through a song, at a position back near the start, while the
/// song plays on (seen on macOS 27.2 at 1 s, 24 s and 50 s into songs, and Control Center fell for it too). That
/// position is ignored until the player reports another. Spotify's back button also starts a new item, but at
/// exactly 0, where the false ones were at 0.057 to 0.19 s.
public struct SnapshotSmoother: Sendable {
    public private(set) var current: NowPlayingSnapshot?
    /// The position being ignored, as the player keeps sending it with every update until it reports a new one.
    private var ignored: (elapsed: TimeInterval, sampledAt: Date)?
    /// Until when a jump back to the start is real, because Sapphire asked for it with Previous.
    private var restartAllowedUntil: Date?

    /// A position this close to the start, on a new item for the same track, may be Spotify's false restart.
    static let restartPosition: TimeInterval = 2
    /// It's only false if it goes back further than this: a smaller step is the player correcting itself.
    static let restartJump: TimeInterval = 0.5
    /// Nor if the song was this close to its end, as when repeating one song.
    static let restartEndMargin: TimeInterval = 5
    /// How long after Previous a jump back to the start is believed.
    static let restartWindow: TimeInterval = 5

    public init() {}

    public mutating func receive(_ snapshot: NowPlayingSnapshot?) -> NowPlayingSnapshot? {
        guard var snapshot else {
            current = nil
            ignored = nil
            return nil
        }
        if let last = current, last.isSameTrack(as: snapshot) {
            if snapshot.duration == nil { snapshot.duration = last.duration }
            if snapshot.artworkData == nil { snapshot.artworkData = last.artworkData }
            if snapshot.elapsed == nil { snapshot.elapsed = last.elapsed(at: snapshot.sampledAt) }
            if snapshot.mediaType == nil { snapshot.mediaType = last.mediaType }
            if let elapsed = snapshot.elapsed, isStillIgnored(snapshot) || isFalseRestart(snapshot, after: last) {
                ignored = (elapsed, snapshot.sampledAt)
                snapshot.elapsed = last.elapsed
                snapshot.sampledAt = last.sampledAt
            } else {
                ignored = nil
            }
        } else {
            ignored = nil
        }
        current = snapshot
        return snapshot
    }

    /// Believes the next jump back to the start, for a few seconds: Previous restarts a song that's under way.
    public mutating func expectRestart(at date: Date = .now) {
        restartAllowedUntil = date.addingTimeInterval(Self.restartWindow)
    }

    private func isStillIgnored(_ snapshot: NowPlayingSnapshot) -> Bool {
        guard let ignored, snapshot.isPlaying else { return false }
        return snapshot.elapsed == ignored.elapsed && snapshot.sampledAt == ignored.sampledAt
    }

    private func isFalseRestart(_ snapshot: NowPlayingSnapshot, after last: NowPlayingSnapshot) -> Bool {
        guard snapshot.isPlaying, last.isPlaying,
              let item = snapshot.itemID, let lastItem = last.itemID, item != lastItem,
              let elapsed = snapshot.elapsed, elapsed > 0, elapsed < Self.restartPosition,
              let expected = last.elapsed(at: snapshot.sampledAt), expected - elapsed > Self.restartJump
        else { return false }
        if let duration = snapshot.duration, expected > duration - Self.restartEndMargin { return false }
        if let restartAllowedUntil, snapshot.sampledAt <= restartAllowedUntil { return false }
        return true
    }

    /// Shows the position Sapphire just asked for, until the player reports one. Players that report a position
    /// replace it as usual; players that don't (Zen) keep counting on from it.
    public mutating func seeked(to position: TimeInterval, at date: Date = .now) -> NowPlayingSnapshot? {
        guard var snapshot = current else { return nil }
        snapshot.elapsed = max(0, snapshot.duration.map { min(position, $0) } ?? position)
        snapshot.sampledAt = date
        current = snapshot
        return snapshot
    }
}

extension NowPlayingSnapshot {
    /// Same title, artist, album and app. Players don't report a track ID that works across apps.
    func isSameTrack(as other: NowPlayingSnapshot) -> Bool {
        title == other.title && artist == other.artist && album == other.album && sourceBundleID == other.sourceBundleID
    }

    /// The same song has the same lyrics whichever app plays it.
    var lyricsKey: String {
        [title, artist ?? "", album ?? ""].joined(separator: "\n")
    }
}
