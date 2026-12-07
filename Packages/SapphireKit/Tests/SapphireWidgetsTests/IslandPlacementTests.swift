import Foundation
import SapphireCore
import Testing
@testable import SapphireWidgets

/// A 14-inch MacBook's display: a 37 pt menu bar and a 70 pt Dock.
private let macBook = IslandPlacement(screen: CGRect(x: 0, y: 0, width: 1470, height: 956),
                                      visible: CGRect(x: 0, y: 70, width: 1470, height: 849))
/// `NowPlayingIsland.size(showsLyrics:)`, without and with lyrics.
private let narrow = CGSize(width: 460, height: 76)
private let wide = CGSize(width: 640, height: 76)

struct IslandPlacementTests {
    @Test func ownPlaceIsCentredUnderTheMenuBar() {
        let home = macBook.home(size: narrow)
        #expect(home == CGRect(x: 505, y: 956 - 37 - 8 - 76, width: 460, height: 76))
        #expect(macBook.frame(size: narrow, at: nil) == home)
        #expect(macBook.isHome(home))
        #expect(macBook.isHome(macBook.home(size: wide)))
    }

    @Test func comesBackWhereItWasLeft() {
        let display = DisplayID(rawValue: "A")
        let left = CGRect(x: 120, y: 300, width: 460, height: 76)
        let position = macBook.position(of: left, on: display)
        #expect(position.display == display)
        #expect(macBook.frame(size: narrow, at: position) == left)
        #expect(!macBook.isHome(left))
    }

    @Test func keepsItsPlaceOnALargerDisplay() {
        let studio = IslandPlacement(screen: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                                     visible: CGRect(x: 0, y: 0, width: 2560, height: 1415))
        let position = IslandPosition(display: nil, x: 0.25, y: 0.5)
        let frame = studio.frame(size: narrow, at: position)
        #expect(frame.midX == 640)
        #expect(frame.midY == 720)
    }

    @Test func staysOnTheDisplayOffTheMenuBarAndDock() {
        let size = narrow
        let corners = [CGPoint(x: -500, y: -500), CGPoint(x: 5000, y: 5000), CGPoint(x: 3, y: 900), CGPoint(x: 1200, y: 40)]
        for corner in corners {
            let frame = macBook.dragged(CGRect(origin: corner, size: size), snapping: true)
            #expect(frame.minX >= 8 && frame.maxX <= 1470 - 8, "\(corner)")
            #expect(frame.minY >= 70 + 8 && frame.maxY <= 956 - 37 - 8, "\(corner)")
        }
        // Dragged up, it stops along its own place's line.
        let up = macBook.dragged(CGRect(x: 100, y: 2000, width: size.width, height: size.height), snapping: true)
        #expect(up.maxY == macBook.home(size: size).maxY)
    }

    @Test func snapsOntoTheMiddleLine() {
        let near = CGRect(x: 505 + 6, y: 400, width: 460, height: 76)
        #expect(macBook.dragged(near, snapping: true).minX == 505)
        #expect(macBook.dragged(near, snapping: false).minX == 511)
        let far = near.offsetBy(dx: 10, dy: 0)
        #expect(macBook.dragged(far, snapping: true).minX == 521)
        // Near the middle and dragged up past the top: back in its own place.
        let home = macBook.dragged(CGRect(x: 502, y: 1000, width: 460, height: 76), snapping: true)
        #expect(macBook.isHome(home))
    }

    @Test func widerForLyricsStaysOnTheDisplay() {
        let atRightEdge = macBook.dragged(CGRect(x: 2000, y: 400, width: narrow.width, height: narrow.height), snapping: true)
        let position = macBook.position(of: atRightEdge, on: nil)
        let widened = macBook.frame(size: wide, at: position)
        #expect(widened.maxX == 1462)
        #expect(macBook.frame(size: narrow, at: position) == atRightEdge)
    }

    @Test func savesAsJSON() throws {
        let position = IslandPosition(display: DisplayID(rawValue: "37D8832A-2D66-02CA-B9F7-8F30A301B230"), x: 0.2, y: 0.7)
        let data = try JSONEncoder().encode(position)
        #expect(try JSONDecoder().decode(IslandPosition.self, from: data) == position)
    }
}
