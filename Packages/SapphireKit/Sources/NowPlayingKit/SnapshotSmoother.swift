import Foundation

/// Evens out what players report, so widgets don't flicker.
///
/// Some players drop fields for a moment while the track hasn't changed: YouTube in Zen loses its duration, position
/// and artwork every few seconds, and stops reporting a position after every seek. While the track stays the same,
/// missing fields are filled in from the last update, with the position extrapolated.
public struct SnapshotSmoother: Sendable {
    public private(set) var current: NowPlayingSnapshot?

    public init() {}

    public mutating func receive(_ snapshot: NowPlayingSnapshot?) -> NowPlayingSnapshot? {
        guard var snapshot else {
            current = nil
            return nil
        }
        if let last = current, last.isSameTrack(as: snapshot) {
            if snapshot.duration == nil { snapshot.duration = last.duration }
            if snapshot.artworkData == nil { snapshot.artworkData = last.artworkData }
            if snapshot.elapsed == nil { snapshot.elapsed = last.elapsed(at: snapshot.sampledAt) }
            if snapshot.mediaType == nil { snapshot.mediaType = last.mediaType }
        }
        current = snapshot
        return snapshot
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
