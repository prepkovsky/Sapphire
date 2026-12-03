import AppKit
import Observation
import OSLog

/// What's playing, shared by every widget that shows it.
///
/// Only one adapter runs, however many widgets there are, and only while at least one of them is on screen:
/// widgets call `beginUse()` when they appear and `endUse()` when they go.
@MainActor
@Observable
public final class NowPlayingState {
    public private(set) var snapshot: NowPlayingSnapshot?
    /// The artwork, decoded once for every widget.
    public private(set) var artwork: NSImage?
    /// The playing app's icon, for widgets to show when it sends no artwork, as YouTube in Zen often doesn't.
    public private(set) var appIcon: NSImage?
    /// `false` when the adapter is missing from the app, or keeps stopping, for example because a macOS update
    /// blocked it.
    public private(set) var isAvailable: Bool
    /// Lyrics for the current track, looked up only while a widget shows them (see `beginLyrics()`).
    /// `nil` while looking, and when there are none.
    public private(set) var lyrics: SyncedLyrics?
    /// When the last song or video went away, or `nil` while there is one, playing or paused. `.distantPast` when
    /// there's been none since the adapter started, since there's no telling how long ago it went. For widgets that
    /// hide when nothing is loaded.
    public var emptySince: Date? {
        snapshot == nil ? emptiedAt : nil
    }
    private var emptiedAt: Date = .distantPast

    @ObservationIgnored private let source: (any NowPlayingSource)?
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var smoother = SnapshotSmoother()
    @ObservationIgnored private var failedStarts = 0
    /// Whether the adapter's last update had a song or video in it. Unlike `snapshot`, never left over from an
    /// earlier run of the adapter.
    @ObservationIgnored private var heardTrack = false
    /// The app `appIcon` belongs to, so it's only looked up when the app changes.
    @ObservationIgnored private var iconApp: String?
    @ObservationIgnored private let lyricsSource: (any LyricsSource)?
    @ObservationIgnored private var lyricsUsers = 0
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    /// The track `lyrics` belong to, or are being looked up for.
    @ObservationIgnored private var lyricsTrack: String?
    /// Lookups this session, found or not, so locking again doesn't ask LRCLIB again. Oldest first.
    @ObservationIgnored private var lyricsCache: [(track: String, lyrics: SyncedLyrics?)] = []
    static let lyricsCacheSize = 50

    /// How many times in a row the adapter may stop before anything arrives, before giving up until the next use.
    static let maxFailedStarts = 3
    static let restartDelay: Duration = .seconds(5)

    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "NowPlayingState")

    public init(source: (any NowPlayingSource)?, lyricsSource: (any LyricsSource)? = nil) {
        self.source = source
        self.lyricsSource = lyricsSource
        isAvailable = source != nil
    }

    public func beginUse() {
        users += 1
        if users == 1 {
            failedStarts = 0
            start()
        }
    }

    public func endUse() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 { stop() }
    }

    /// Widgets that show lyrics call this when they appear, and `endLyrics()` when they go. Lyrics are only looked
    /// up while at least one does, because each lookup tells LRCLIB what's playing.
    public func beginLyrics() {
        lyricsUsers += 1
        if lyricsUsers == 1 { updateLyrics() }
    }

    public func endLyrics() {
        guard lyricsUsers > 0 else { return }
        lyricsUsers -= 1
    }

    /// Stops the adapter for good, for when Sapphire quits.
    public func shutDown() {
        users = 0
        stop()
    }

    public func send(_ command: PlaybackCommand) async {
        guard let source else { return }
        do {
            try await source.send(command)
        } catch {
            log.error("\(command.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Seeks relative to where playback is now.
    public func skip(by seconds: TimeInterval) async {
        guard let position = snapshot?.elapsed(at: .now) else { return }
        await seek(to: position + seconds)
    }

    public func seek(to position: TimeInterval) async {
        guard let source, snapshot != nil else { return }
        // Shown right away, rather than when the player gets round to reporting it.
        if let moved = smoother.seeked(to: position) { snapshot = moved }
        do {
            try await source.seek(to: max(0, position))
        } catch {
            log.error("Seek failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func start() {
        guard let source, task == nil else { return }
        heardTrack = false
        emptiedAt = .distantPast
        task = Task { [weak self] in
            for await snapshot in source.updates {
                self?.receive(snapshot)
            }
            if !Task.isCancelled { self?.streamEnded() }
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
    }

    private func receive(_ update: NowPlayingSnapshot?) {
        failedStarts = 0
        isAvailable = true
        let smoothed = smoother.receive(update)
        if heardTrack, smoothed == nil { emptiedAt = .now }
        heardTrack = smoothed != nil
        if smoothed?.artworkData != snapshot?.artworkData {
            artwork = smoothed?.artworkData.flatMap(NSImage.init(data:))
        }
        if smoothed?.sourceBundleID != iconApp {
            iconApp = smoothed?.sourceBundleID
            appIcon = iconApp.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
        if smoothed != snapshot {
            snapshot = smoothed
            updateLyrics()
        }
    }

    private func updateLyrics() {
        guard let snapshot else {
            lyrics = nil
            lyricsTrack = nil
            return
        }
        let track = snapshot.lyricsKey
        guard lyricsUsers > 0, let lyricsSource, track != lyricsTrack else { return }
        lyricsTrack = track
        lyricsTask?.cancel()
        if let cached = lyricsCache.first(where: { $0.track == track }) {
            lyrics = cached.lyrics
            return
        }
        lyrics = nil
        let (title, artist, album, duration) = (snapshot.title, snapshot.artist, snapshot.album, snapshot.duration)
        lyricsTask = Task { [weak self] in
            do {
                let found = try await lyricsSource.lyrics(title: title, artist: artist, album: album, duration: duration)
                guard !Task.isCancelled, let self, self.lyricsTrack == track else { return }
                self.remember(found, for: track)
                self.lyrics = found
                self.log.notice("Lyrics: \(found.map { "\($0.lines.count) lines" } ?? "none found", privacy: .public)")
            } catch {
                // Not remembered, so the next time the widget appears tries again.
                guard !Task.isCancelled, let self, self.lyricsTrack == track else { return }
                self.lyricsTrack = nil
                self.log.error("Lyrics lookup failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    private func remember(_ lyrics: SyncedLyrics?, for track: String) {
        lyricsCache.removeAll { $0.track == track }
        lyricsCache.append((track, lyrics))
        if lyricsCache.count > Self.lyricsCacheSize { lyricsCache.removeFirst() }
    }

    private func streamEnded() {
        task = nil
        failedStarts += 1
        guard users > 0, failedStarts <= Self.maxFailedStarts else {
            if users > 0 {
                isAvailable = false
                log.error("The adapter keeps stopping; giving up until the next widget appears")
            }
            return
        }
        log.notice("The adapter stopped; restarting in \(Self.restartDelay, privacy: .public)")
        task = Task { [weak self] in
            try? await Task.sleep(for: Self.restartDelay)
            guard !Task.isCancelled, let self else { return }
            self.task = nil
            if self.users > 0 { self.start() }
        }
    }
}
