import Foundation
import os
import Testing
@testable import NowPlayingKit

struct SnapshotSmootherTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    private func song(_ title: String = "Song", elapsed: TimeInterval? = 30, duration: TimeInterval? = 200,
                      artwork: Data? = Data([1]), at offset: TimeInterval = 0, rate: Double = 1) -> NowPlayingSnapshot {
        NowPlayingSnapshot(title: title, artist: "Band", artworkData: artwork, duration: duration, elapsed: elapsed,
                           sampledAt: start.addingTimeInterval(offset), playbackRate: rate, sourceBundleID: "app.zen-browser.zen")
    }

    @Test func fillsDroppedFieldsForTheSameTrack() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(song())
        let filled = smoother.receive(song(elapsed: nil, duration: nil, artwork: nil, at: 10))
        #expect(filled?.duration == 200)
        #expect(filled?.artworkData == Data([1]))
        #expect(filled?.elapsed == 40)
    }

    @Test func keepsTheMediaTypeForTheSameTrack() {
        var smoother = SnapshotSmoother()
        var video = song()
        video.mediaType = .video
        _ = smoother.receive(video)
        #expect(smoother.receive(song(at: 10))?.mediaType == .video)
        #expect(smoother.receive(song("Next", at: 20))?.mediaType == nil)
    }

    @Test func keepsWhatThePlayerReports() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(song())
        let reported = smoother.receive(song(elapsed: 90, duration: 180, artwork: Data([2]), at: 10))
        #expect(reported?.elapsed == 90)
        #expect(reported?.duration == 180)
        #expect(reported?.artworkData == Data([2]))
    }

    @Test func startsFreshOnANewTrack() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(song())
        let next = smoother.receive(song("Next", elapsed: nil, duration: nil, artwork: nil, at: 10))
        #expect(next?.duration == nil)
        #expect(next?.artworkData == nil)
        #expect(next?.elapsed == nil)
    }

    @Test func showsTheSeekTargetUntilThePlayerReports() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(song())
        #expect(smoother.seeked(to: 120, at: start.addingTimeInterval(5))?.elapsed == 120)
        // Zen reports nothing after a seek: count on from the target.
        let after = smoother.receive(song(elapsed: nil, at: 8))
        #expect(after?.elapsed == 123)
    }

    @Test func keepsSeeksInsideTheTrack() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(song())
        #expect(smoother.seeked(to: 500)?.elapsed == 200)
        #expect(smoother.seeked(to: -5)?.elapsed == 0)
    }

    @Test func forgetsEverythingWhenNothingPlays() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(song())
        #expect(smoother.receive(nil) == nil)
        #expect(smoother.seeked(to: 10) == nil)
        #expect(smoother.receive(song(elapsed: nil, at: 10))?.elapsed == nil)
    }

    private func item(_ id: String, elapsed: TimeInterval, at offset: TimeInterval, rate: Double = 1,
                      artwork: Data? = Data([1])) -> NowPlayingSnapshot {
        var snapshot = song(elapsed: elapsed, artwork: artwork, at: offset, rate: rate)
        snapshot.itemID = id
        return snapshot
    }

    private func position(_ snapshot: NowPlayingSnapshot?, at offset: TimeInterval) -> TimeInterval? {
        snapshot?.elapsed(at: start.addingTimeInterval(offset))
    }

    @Test func ignoresSpotifysFalseRestart() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 0, at: 0))
        // As seen: a new item 50 s in, at 0.19 s, while the song plays on.
        #expect(position(smoother.receive(item("B", elapsed: 0.19, at: 50)), at: 60) == 60)
    }

    @Test func keepsIgnoringItUntilThePlayerReportsAgain() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 0, at: 0))
        _ = smoother.receive(item("B", elapsed: 0.19, at: 50))
        // Other fields change, and the adapter sends the false position along with them.
        #expect(position(smoother.receive(item("B", elapsed: 0.19, at: 50, artwork: Data([2]))), at: 60) == 60)
        // Paused: a position of its own.
        #expect(position(smoother.receive(item("B", elapsed: 70, at: 70, rate: 0)), at: 80) == 70)
    }

    @Test func believesSpotifysBackButton() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 0, at: 0))
        // As seen: a new item too, but at exactly 0.
        #expect(smoother.receive(item("B", elapsed: 0, at: 10))?.elapsed == 0)
    }

    @Test func believesARestartOnTheSameItem() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 0, at: 0))
        #expect(smoother.receive(item("A", elapsed: 0.1, at: 50))?.elapsed == 0.1)
    }

    @Test func believesARestartAfterPrevious() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 0, at: 0))
        smoother.expectRestart(at: start.addingTimeInterval(49))
        #expect(smoother.receive(item("B", elapsed: 0.1, at: 50))?.elapsed == 0.1)
    }

    @Test func previousOnlyCoversTheNextFewSeconds() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 0, at: 0))
        smoother.expectRestart(at: start.addingTimeInterval(20))
        #expect(position(smoother.receive(item("B", elapsed: 0.1, at: 50)), at: 60) == 60)
    }

    @Test func believesRepeatOne() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 0, at: 0))
        #expect(smoother.receive(item("B", elapsed: 0.1, at: 199))?.elapsed == 0.1)
    }

    @Test func ignoresAFalseRestartRightAfterTheStart() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 0, at: 0))
        // Also seen: a new item 1 s in, at 0.06 s.
        #expect(position(smoother.receive(item("B", elapsed: 0.06, at: 1)), at: 10) == 10)
    }

    @Test func believesASmallCorrection() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 0, at: 0))
        #expect(smoother.receive(item("B", elapsed: 0.8, at: 1))?.elapsed == 0.8)
    }

    @Test func believesARestartAfterAPause() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(item("A", elapsed: 50, at: 0, rate: 0))
        #expect(smoother.receive(item("B", elapsed: 0.1, at: 10))?.elapsed == 0.1)
    }

    @Test func believesPlayersWithoutItems() {
        var smoother = SnapshotSmoother()
        _ = smoother.receive(song(elapsed: 0))
        #expect(smoother.receive(song(elapsed: 0.1, at: 50))?.elapsed == 0.1)
    }
}

/// Stands in for the adapter: tests push snapshots and read back what was asked of it.
final class FakeSource: NowPlayingSource {
    private let continuations = OSAllocatedUnfairLock(initialState: [AsyncStream<NowPlayingSnapshot?>.Continuation]())
    private let counts = OSAllocatedUnfairLock(initialState: (started: 0, running: 0))
    let seeks = OSAllocatedUnfairLock(initialState: [TimeInterval]())
    let commands = OSAllocatedUnfairLock(initialState: [PlaybackCommand]())

    var started: Int { counts.withLock { $0.started } }
    var running: Int { counts.withLock { $0.running } }

    var updates: AsyncStream<NowPlayingSnapshot?> {
        AsyncStream { continuation in
            counts.withLock { $0.started += 1; $0.running += 1 }
            continuations.withLock { $0.append(continuation) }
            continuation.onTermination = { [counts] _ in counts.withLock { $0.running -= 1 } }
        }
    }

    func emit(_ snapshot: NowPlayingSnapshot?) {
        continuations.withLock { all in all.forEach { $0.yield(snapshot) } }
    }

    /// Ends every stream, as when the adapter process exits.
    func finish() {
        continuations.withLock { all in
            all.forEach { $0.finish() }
            all.removeAll()
        }
    }

    func send(_ command: PlaybackCommand) async throws { commands.withLock { $0.append(command) } }
    func seek(to position: TimeInterval) async throws { seeks.withLock { $0.append(position) } }

    /// What `check()` finds, and how many times it was asked.
    let checkResult = OSAllocatedUnfairLock(initialState: SourceCheck.works)
    let checks = OSAllocatedUnfairLock(initialState: 0)

    func check() async -> SourceCheck {
        checks.withLock { $0 += 1 }
        return checkResult.withLock { $0 }
    }
}

@MainActor
struct NowPlayingStateTests {
    private func eventually(_ condition: () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting for a condition")
    }

    @Test func knowsThePlayingAppsIcon() async {
        let source = FakeSource()
        let state = NowPlayingState(source: source)
        state.beginUse()
        await eventually { source.running == 1 }
        // Safari is on every Mac.
        source.emit(NowPlayingSnapshot(title: "Video", playbackRate: 1, sourceBundleID: "com.apple.Safari"))
        await eventually { state.appIcon != nil }
        source.emit(NowPlayingSnapshot(title: "Video", playbackRate: 1, sourceBundleID: "com.example.notInstalled"))
        await eventually { state.snapshot?.sourceBundleID == "com.example.notInstalled" }
        #expect(state.appIcon == nil)
        source.emit(NowPlayingSnapshot(title: "Song", playbackRate: 1, sourceBundleID: "com.apple.Safari"))
        await eventually { state.appIcon != nil }
        source.emit(nil)
        await eventually { state.snapshot == nil }
        #expect(state.appIcon == nil)
        state.shutDown()
    }

    @Test func runsOneStreamWhileAnyWidgetUsesIt() async {
        let source = FakeSource()
        let state = NowPlayingState(source: source)
        #expect(source.started == 0)
        state.beginUse()
        state.beginUse()
        await eventually { source.running == 1 }
        #expect(source.started == 1)
        state.endUse()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(source.running == 1)
        state.endUse()
        await eventually { source.running == 0 }
    }

    @Test func publishesSnapshotsAndArtwork() async {
        let source = FakeSource()
        let state = NowPlayingState(source: source)
        state.beginUse()
        await eventually { source.running == 1 }
        source.emit(NowPlayingSnapshot(title: "Song", elapsed: 10, playbackRate: 1))
        await eventually { state.snapshot?.title == "Song" }
        source.emit(nil)
        await eventually { state.snapshot == nil }
        state.shutDown()
    }

    @Test func seeksRelativeToNowAndShowsItAtOnce() async {
        let source = FakeSource()
        let state = NowPlayingState(source: source)
        state.beginUse()
        await eventually { source.running == 1 }
        source.emit(NowPlayingSnapshot(title: "Song", duration: 200, elapsed: 30, sampledAt: .now, playbackRate: 0))
        await eventually { state.snapshot != nil }
        await state.skip(by: 15)
        #expect(source.seeks.withLock { $0 } == [45])
        #expect(state.snapshot?.elapsed == 45)
        state.shutDown()
    }

    @Test func knowsWhenTheLastSongWent() async throws {
        let source = FakeSource()
        let state = NowPlayingState(source: source)
        state.beginUse()
        await eventually { source.running == 1 }
        // Nothing loaded before the adapter started: there's no telling for how long.
        #expect(state.emptySince == .distantPast)
        source.emit(NowPlayingSnapshot(title: "Song", playbackRate: 1))
        await eventually { state.snapshot != nil }
        #expect(state.emptySince == nil)
        // Paused still counts as loaded.
        source.emit(NowPlayingSnapshot(title: "Song", playbackRate: 0))
        await eventually { state.snapshot?.isPlaying == false }
        #expect(state.emptySince == nil)
        let emptied = Date.now
        source.emit(nil)
        await eventually { state.snapshot == nil }
        #expect(try #require(state.emptySince) >= emptied)
        state.shutDown()
    }

    @Test func forgetsSongsFromAnEarlierRun() async {
        let source = FakeSource()
        let state = NowPlayingState(source: source)
        state.beginUse()
        await eventually { source.running == 1 }
        source.emit(NowPlayingSnapshot(title: "Song", playbackRate: 1))
        await eventually { state.snapshot != nil }
        state.endUse()
        await eventually { source.running == 0 }
        // The app was quit while no widget was showing, then one appeared again.
        state.beginUse()
        await eventually { source.running == 1 }
        source.emit(nil)
        await eventually { state.snapshot == nil }
        #expect(state.emptySince == .distantPast)
        state.shutDown()
    }

    @Test func passesCommandsOn() async {
        let source = FakeSource()
        let state = NowPlayingState(source: source)
        await state.send(.togglePlayPause)
        #expect(source.commands.withLock { $0 } == [.togglePlayPause])
    }

    @Test func isUnavailableWithoutAnAdapter() {
        let state = NowPlayingState(source: nil)
        state.beginUse()
        #expect(!state.isAvailable)
        #expect(state.problem == .missing)
        #expect(state.snapshot == nil)
    }

    @Test func aFailedCheckIsAProblemUntilASongComesThrough() async throws {
        let source = FakeSource()
        source.checkResult.withLock { $0 = .broken("MediaRemote didn't answer") }
        let state = NowPlayingState(source: source)
        state.beginUse()
        await eventually { source.running == 1 }
        await state.check()
        #expect(state.problem == .blocked)
        #expect(!state.isAvailable)
        #expect(state.lastChecked != nil)

        // Nothing playing is what a blocked adapter reports too, so it proves nothing.
        source.emit(nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(state.problem == .blocked)
        source.emit(NowPlayingSnapshot(title: "Song", playbackRate: 1))
        await eventually { state.problem == nil }
        state.shutDown()
    }

    @Test func aSongComingThroughIsProofEnough() async {
        let source = FakeSource()
        let state = NowPlayingState(source: source)
        state.beginUse()
        await eventually { source.running == 1 }
        source.emit(NowPlayingSnapshot(title: "Song", playbackRate: 1))
        await eventually { state.snapshot != nil }
        await state.check()
        #expect(source.checks.withLock { $0 } == 0)
        #expect(state.lastChecked != nil)
        state.shutDown()
    }

    @Test func aCheckThatCantTellChangesNothing() async {
        let source = FakeSource()
        let state = NowPlayingState(source: source)
        source.checkResult.withLock { $0 = .broken("blocked") }
        await state.check()
        #expect(state.problem == .blocked)
        source.checkResult.withLock { $0 = .inconclusive("the test client didn't start") }
        await state.check()
        #expect(state.problem == .blocked)
        source.checkResult.withLock { $0 = .works }
        await state.check()
        #expect(state.problem == nil)
        #expect(source.checks.withLock { $0 } == 3)
    }
}

struct OrphanedAdapterTests {
    @Test func readsAProcesssArguments() throws {
        let arguments = try #require(MediaRemoteAdapterSource.arguments(of: getpid()))
        #expect(arguments == CommandLine.arguments)
    }
}
