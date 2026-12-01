import Foundation
import os
import Testing
@testable import NowPlayingKit

struct SyncedLyricsTests {
    @Test func readsTimedLines() throws {
        let lyrics = try #require(SyncedLyrics(lrc: """
        [ar:Band]
        [00:01.50] First
        [00:04.00][01:10.25] Chorus
        [00:07.00]
        """))
        #expect(lyrics.lines == [
            .init(time: 1.5, text: "First"), .init(time: 4, text: "Chorus"),
            .init(time: 7, text: ""), .init(time: 70.25, text: "Chorus"),
        ])
    }

    @Test func needsAtLeastOneTimedLine() {
        #expect(SyncedLyrics(lrc: "[ar:Band]\nJust words") == nil)
        #expect(SyncedLyrics(lrc: "") == nil)
    }

    @Test func findsTheLineBeingSung() throws {
        let lyrics = try #require(SyncedLyrics(lrc: "[00:02.00] One\n[00:05.00] Two"))
        #expect(lyrics.index(at: 1) == nil)
        #expect(lyrics.index(at: 2) == 0)
        #expect(lyrics.index(at: 4.9) == 0)
        #expect(lyrics.index(at: 500) == 1)
    }
}

/// Stands in for LRCLIB: counts lookups and answers from a table.
final class FakeLyricsSource: LyricsSource {
    let lookups = OSAllocatedUnfairLock(initialState: [String]())
    private let answers: [String: SyncedLyrics]

    init(_ answers: [String: SyncedLyrics]) {
        self.answers = answers
    }

    func lyrics(title: String, artist: String?, album: String?, duration: TimeInterval?) async throws -> SyncedLyrics? {
        lookups.withLock { $0.append(title) }
        return answers[title]
    }
}

@MainActor
struct NowPlayingLyricsTests {
    private let songLyrics = SyncedLyrics(lrc: "[00:01.00] Hello")!

    private func eventually(_ condition: () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting for a condition")
    }

    private func playing(_ title: String) -> NowPlayingSnapshot {
        NowPlayingSnapshot(title: title, artist: "Band", elapsed: 0, playbackRate: 1)
    }

    @Test func looksUpOnlyWhileAWidgetShowsLyrics() async {
        let source = FakeSource()
        let lyricsSource = FakeLyricsSource(["Song": songLyrics])
        let state = NowPlayingState(source: source, lyricsSource: lyricsSource)
        state.beginUse()
        await eventually { source.running == 1 }
        source.emit(playing("Song"))
        await eventually { state.snapshot != nil }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(lyricsSource.lookups.withLock { $0 }.isEmpty)
        state.beginLyrics()
        await eventually { state.lyrics == songLyrics }
        state.shutDown()
    }

    @Test func looksUpEachSongOnce() async {
        let source = FakeSource()
        let lyricsSource = FakeLyricsSource(["Song": songLyrics])
        let state = NowPlayingState(source: source, lyricsSource: lyricsSource)
        state.beginUse()
        state.beginLyrics()
        await eventually { source.running == 1 }
        source.emit(playing("Song"))
        await eventually { state.lyrics != nil }
        source.emit(playing("Other"))
        await eventually { lyricsSource.lookups.withLock { $0 } == ["Song", "Other"] }
        #expect(state.lyrics == nil)
        source.emit(playing("Song"))
        await eventually { state.lyrics == songLyrics }
        #expect(lyricsSource.lookups.withLock { $0 } == ["Song", "Other"])
        state.shutDown()
    }

    @Test func forgetsLyricsWhenNothingPlays() async {
        let source = FakeSource()
        let state = NowPlayingState(source: source, lyricsSource: FakeLyricsSource(["Song": songLyrics]))
        state.beginUse()
        state.beginLyrics()
        await eventually { source.running == 1 }
        source.emit(playing("Song"))
        await eventually { state.lyrics != nil }
        source.emit(nil)
        await eventually { state.lyrics == nil }
        state.shutDown()
    }
}
