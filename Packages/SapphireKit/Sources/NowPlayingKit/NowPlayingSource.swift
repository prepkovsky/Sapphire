import Foundation

/// Something that knows what's playing and can control it: the system-wide MediaRemote adapter,
/// AppleScript for Spotify and Music, or a browser extension.
public protocol NowPlayingSource: Sendable {
    /// Emits a new snapshot whenever something changes, and `nil` when nothing is playing.
    var updates: AsyncStream<NowPlayingSnapshot?> { get }
    func send(_ command: PlaybackCommand) async throws
    func seek(to position: TimeInterval) async throws
    /// Whether the source can see what's playing at all, which `updates` can't tell from nothing playing.
    func check() async -> SourceCheck
}

extension NowPlayingSource {
    public func check() async -> SourceCheck {
        .inconclusive("This source can't be checked")
    }
}

/// What checking a source found.
public enum SourceCheck: Equatable, Sendable {
    case works
    /// It can't see what's playing, and why, for the log.
    case broken(String)
    /// The check couldn't tell, and why.
    case inconclusive(String)
}
