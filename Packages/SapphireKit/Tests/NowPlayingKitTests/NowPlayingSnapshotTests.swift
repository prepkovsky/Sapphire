import Foundation
import Testing
@testable import NowPlayingKit

struct NowPlayingSnapshotTests {
    private let sampledAt = Date(timeIntervalSinceReferenceDate: 1_000)

    private func track(elapsed: TimeInterval?, duration: TimeInterval? = 200, rate: Double) -> NowPlayingSnapshot {
        NowPlayingSnapshot(title: "Song", duration: duration, elapsed: elapsed, sampledAt: sampledAt, playbackRate: rate)
    }

    private func later(_ seconds: TimeInterval) -> Date {
        sampledAt.addingTimeInterval(seconds)
    }

    @Test func advancesWhilePlaying() {
        #expect(track(elapsed: 30, rate: 1).elapsed(at: later(10)) == 40)
    }

    @Test func staysPutWhilePaused() {
        #expect(track(elapsed: 30, rate: 0).elapsed(at: later(10)) == 30)
    }

    @Test func followsPlaybackRate() {
        #expect(track(elapsed: 30, rate: 2).elapsed(at: later(10)) == 50)
    }

    @Test func stopsAtTheEnd() {
        #expect(track(elapsed: 195, rate: 1).elapsed(at: later(10)) == 200)
    }

    @Test func neverGoesNegative() {
        #expect(track(elapsed: 2, rate: 1).elapsed(at: later(-10)) == 0)
    }

    @Test func isOpenEndedWithoutDuration() {
        #expect(track(elapsed: 30, duration: nil, rate: 1).elapsed(at: later(1_000)) == 1_030)
    }

    @Test func isUnknownWithoutElapsed() {
        #expect(track(elapsed: nil, rate: 1).elapsed(at: later(10)) == nil)
    }

    @Test func isPlayingFollowsRate() {
        #expect(track(elapsed: 0, rate: 1).isPlaying)
        #expect(!track(elapsed: 0, rate: 0).isPlaying)
    }
}
