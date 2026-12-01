import Foundation

/// Something that knows what's playing and can control it: the system-wide MediaRemote adapter,
/// AppleScript for Spotify and Music, or a browser extension.
public protocol NowPlayingSource: Sendable {
    /// Emits a new snapshot whenever something changes, and `nil` when nothing is playing.
    var updates: AsyncStream<NowPlayingSnapshot?> { get }
    func send(_ command: PlaybackCommand) async throws
    func seek(to position: TimeInterval) async throws
}
