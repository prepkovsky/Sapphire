import Foundation
import Testing
@testable import NowPlayingKit

struct AdapterStateTests {
    private let receivedAt = Date(timeIntervalSince1970: 2_000_000_000)

    private func line(diff: Bool, _ payload: String) -> Data {
        Data(#"{"type":"data","diff":\#(diff),"payload":\#(payload)}"#.utf8)
    }

    private func state(_ lines: Data...) throws -> AdapterState {
        var state = AdapterState()
        for line in lines { try state.apply(line) }
        return state
    }

    private let spotify = #"""
    {"title":"Song","artist":"Band","album":"Record","bundleIdentifier":"com.spotify.client","playing":true,
     "playbackRate":1,"durationMicros":200000000,"elapsedTimeMicros":30500000,"timestampEpochMicros":1796122692000000,
     "artworkData":"AQID","artworkMimeType":"image/jpeg",
     "supportedCommands":[{"id":0,"name":"Play","enabled":true},{"id":1,"name":"Pause","enabled":true},
                          {"id":4,"name":"NextTrack","enabled":true},{"id":5,"name":"PreviousTrack","enabled":false},
                          {"id":24,"name":"SeekToPlaybackPosition","enabled":true}]}
    """#

    @Test func readsAFullPayload() throws {
        let snapshot = try #require(try state(line(diff: false, spotify)).snapshot(receivedAt: receivedAt))
        #expect(snapshot.title == "Song")
        #expect(snapshot.artist == "Band")
        #expect(snapshot.album == "Record")
        #expect(snapshot.artworkData == Data([1, 2, 3]))
        #expect(snapshot.duration == 200)
        #expect(snapshot.elapsed == 30.5)
        #expect(snapshot.sampledAt == Date(timeIntervalSince1970: 1_796_122_692))
        #expect(snapshot.playbackRate == 1)
        #expect(snapshot.sourceBundleID == "com.spotify.client")
    }

    @Test func keepsOnlyEnabledCommandsItKnows() throws {
        let snapshot = try #require(try state(line(diff: false, spotify)).snapshot(receivedAt: receivedAt))
        #expect(snapshot.supportedCommands == [.play, .pause, .nextTrack])
    }

    @Test func knowsWhetherThePlayerSeeks() throws {
        #expect(try #require(try state(line(diff: false, spotify)).snapshot(receivedAt: receivedAt)).canSeek)
        let netflix = try state(line(diff: false, #"{"title":"Netflix","playing":true,"supportedCommands":[{"id":0,"enabled":true}]}"#))
        #expect(netflix.snapshot(receivedAt: receivedAt)?.canSeek == false)
    }

    @Test func appliesDiffs() throws {
        let snapshot = try #require(try state(
            line(diff: false, spotify),
            line(diff: true, #"{"elapsedTimeMicros":60000000,"artist":null}"#)
        ).snapshot(receivedAt: receivedAt))
        #expect(snapshot.elapsed == 60)
        #expect(snapshot.artist == nil)
        #expect(snapshot.title == "Song")
        #expect(snapshot.artworkData == Data([1, 2, 3]))
    }

    @Test func fullPayloadReplacesEverything() throws {
        let snapshot = try #require(try state(
            line(diff: false, spotify),
            line(diff: false, #"{"title":"Video","bundleIdentifier":"com.google.Chrome","playing":true}"#)
        ).snapshot(receivedAt: receivedAt))
        #expect(snapshot.artist == nil)
        #expect(snapshot.artworkData == nil)
        #expect(snapshot.duration == nil)
        #expect(snapshot.supportedCommands.isEmpty)
        #expect(snapshot.sampledAt == receivedAt)
    }

    @Test func emptyPayloadMeansNothingIsPlaying() throws {
        #expect(try state(line(diff: false, spotify), line(diff: false, "{}")).snapshot(receivedAt: receivedAt) == nil)
    }

    @Test func pausedHasNoRate() throws {
        let snapshot = try state(line(diff: false, spotify), line(diff: true, #"{"playing":false}"#)).snapshot(receivedAt: receivedAt)
        #expect(snapshot?.playbackRate == 0)
    }

    @Test func prefersTheBrowserOverItsHelper() throws {
        let snapshot = try state(line(diff: false, #"""
        {"title":"Netflix","artist":"","album":"","bundleIdentifier":"com.apple.WebKit.GPU",
         "parentApplicationBundleIdentifier":"com.apple.Safari","playing":true,"playbackRate":1}
        """#)).snapshot(receivedAt: receivedAt)
        #expect(snapshot?.sourceBundleID == "com.apple.Safari")
        #expect(snapshot?.artist == nil)
        #expect(snapshot?.album == nil)
    }

    @Test func readsTheMediaType() throws {
        func type(_ value: String) throws -> NowPlayingSnapshot.MediaType? {
            try state(line(diff: false, #"{"title":"Song","mediaType":"\#(value)"}"#)).snapshot(receivedAt: receivedAt)?.mediaType
        }
        #expect(try type("kMRMediaRemoteNowPlayingInfoTypeAudio") == .audio)
        #expect(try type("kMRMediaRemoteNowPlayingInfoTypeVideo") == .video)
        #expect(try type("kMRMediaRemoteNowPlayingInfoTypeSomethingNew") == nil)
        #expect(try state(line(diff: false, spotify)).snapshot(receivedAt: receivedAt)?.mediaType == nil)
    }

    @Test func readsTheItemID() throws {
        let snapshot = try state(line(diff: false, #"{"title":"Song","contentItemIdentifier":"6DBC4D7A"}"#))
            .snapshot(receivedAt: receivedAt)
        #expect(snapshot?.itemID == "6DBC4D7A")
        #expect(try state(line(diff: false, spotify)).snapshot(receivedAt: receivedAt)?.itemID == nil)
    }

    @Test func needsATitle() throws {
        #expect(try state(line(diff: false, #"{"title":"","playing":true}"#)).snapshot(receivedAt: receivedAt) == nil)
    }

    @Test func rejectsOtherLines() {
        var state = AdapterState()
        #expect(throws: AdapterStateError.self) { try state.apply(Data(#"{"type":"other"}"#.utf8)) }
        #expect(throws: (any Error).self) { try state.apply(Data("not json".utf8)) }
    }

    @Test func summaryHasNoValues() throws {
        let summary = try state(line(diff: false, spotify)).summary
        #expect(!summary.contains("Song"))
        #expect(!summary.contains("Band"))
        #expect(summary.contains("title"))
        #expect(summary.contains("NextTrack"))
        #expect(!summary.contains("PreviousTrack"))
    }

    @Test func commandIDsRoundTrip() {
        for command in PlaybackCommand.allCases {
            #expect(PlaybackCommand(mediaRemoteID: command.mediaRemoteID) == command)
        }
        #expect(PlaybackCommand(mediaRemoteID: 3) == nil)
    }
}

struct LineBufferTests {
    private func lines(_ chunks: String...) -> [String] {
        var buffer = LineBuffer()
        return chunks.flatMap { buffer.append(Data($0.utf8)) }.map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func splitsLinesInOneChunk() {
        #expect(lines("a\nbc\n") == ["a", "bc"])
    }

    @Test func joinsLinesAcrossChunks() {
        #expect(lines("ab", "cd", "e\nf", "g\n") == ["abcde", "fg"])
    }

    @Test func holdsBackAnUnfinishedLine() {
        #expect(lines("done\nnot yet") == ["done"])
    }

    @Test func dropsEmptyLines() {
        #expect(lines("\n\na\n\n") == ["a"])
    }

    @Test func handlesChunksThatAreSlices() {
        var buffer = LineBuffer()
        let data = Data("xxone\ntwo\n".utf8)
        let slice = data[2...]
        #expect(buffer.append(slice).map { String(decoding: $0, as: UTF8.self) } == ["one", "two"])
    }
}
