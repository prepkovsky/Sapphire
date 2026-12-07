import Foundation
import Testing
@testable import SapphireWidgets

struct IslandKindTests {
    @Test func showsWhicheverHasSomethingToShow() {
        for picked in [IslandKind.nowPlaying, .note] {
            #expect(IslandKind.shown(nowPlaying: true, note: false, picked: picked) == .nowPlaying)
            #expect(IslandKind.shown(nowPlaying: false, note: true, picked: picked) == .note)
            #expect(IslandKind.shown(nowPlaying: false, note: false, picked: picked) == nil)
        }
    }

    @Test func showsThePickedOneWhileBothHaveSomething() {
        #expect(IslandKind.shown(nowPlaying: true, note: true, picked: .note) == .note)
        #expect(IslandKind.shown(nowPlaying: true, note: true, picked: .nowPlaying) == .nowPlaying)
    }

    @Test func switchesToTheOther() {
        #expect(IslandKind.nowPlaying.other == .note)
        #expect(IslandKind.note.other == .nowPlaying)
    }

    @Test @MainActor func noteIslandIsAsBigAsNowPlayingWithoutLyrics() {
        #expect(NoteIsland.size == NowPlayingIsland.size(showsLyrics: false))
    }
}

struct PinnedNoteTests {
    @Test func keepsTheNoteWithoutSpaceAroundIt() {
        #expect(PinnedNote.text(from: "  Call Mum at 6 \n\n") == "Call Mum at 6")
        #expect(PinnedNote.text(from: "Line one\nLine two") == "Line one\nLine two")
    }

    @Test func keepsNothingOfAnEmptyNote() {
        #expect(PinnedNote.text(from: "") == nil)
        #expect(PinnedNote.text(from: " \n\t ") == nil)
    }

    @Test func comesBackAsItWasSaved() throws {
        for note in [PinnedNote(text: "Buy milk 🥛"), PinnedNote(text: "Later", isPinned: false)] {
            let data = try JSONEncoder().encode(note)
            #expect(try JSONDecoder().decode(PinnedNote.self, from: data) == note)
        }
    }

    /// As a newer Sapphire might save it, with something this one doesn't know, or an older one without `isPinned`.
    @Test func readsWhatItKnows() throws {
        let newer = try JSONDecoder().decode(PinnedNote.self, from: Data(#"{"text": "Hi", "isPinned": false, "color": "blue"}"#.utf8))
        #expect(newer == PinnedNote(text: "Hi", isPinned: false))
        let older = try JSONDecoder().decode(PinnedNote.self, from: Data(#"{"text": "Hi"}"#.utf8))
        #expect(older == PinnedNote(text: "Hi", isPinned: true))
    }
}
