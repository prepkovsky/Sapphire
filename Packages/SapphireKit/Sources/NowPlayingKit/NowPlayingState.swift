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
    /// `false` when the adapter is missing from the app, or keeps stopping, for example because a macOS update
    /// blocked it.
    public private(set) var isAvailable: Bool

    @ObservationIgnored private let source: (any NowPlayingSource)?
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var smoother = SnapshotSmoother()
    @ObservationIgnored private var failedStarts = 0

    /// How many times in a row the adapter may stop before anything arrives, before giving up until the next use.
    static let maxFailedStarts = 3
    static let restartDelay: Duration = .seconds(5)

    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "NowPlayingState")

    public init(source: (any NowPlayingSource)?) {
        self.source = source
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
        if smoothed?.artworkData != snapshot?.artworkData {
            artwork = smoothed?.artworkData.flatMap(NSImage.init(data:))
        }
        if smoothed != snapshot { snapshot = smoothed }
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
