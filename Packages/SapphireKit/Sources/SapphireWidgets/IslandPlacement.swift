import CoreGraphics
import SapphireCore

/// Where the island was dragged to: its centre, as a fraction of its display's width and height from the top left,
/// as widgets are placed, so it keeps its place on a display of another size.
public struct IslandPosition: Codable, Hashable, Sendable {
    /// The display it was left on; the main display while that one isn't connected. `nil` for a display macOS gives
    /// no UUID.
    public var display: DisplayID?
    public var x: Double
    public var y: Double

    public init(display: DisplayID?, x: Double, y: Double) {
        self.display = display
        self.x = x
        self.y = y
    }
}

/// A drag of the island, for its host to move its window.
public enum IslandDrag: Equatable, Sendable {
    /// How far the pointer has gone since it was pressed, on screen, as AppKit measures it: up is positive.
    case moved(CGSize)
    case ended
}

/// Where the island goes on one display, in AppKit's screen coordinates (from the bottom left of the main display).
public struct IslandPlacement: Sendable {
    /// The whole display, and the part of it the menu bar and the Dock leave.
    public var screen: CGRect
    public var visible: CGRect

    /// Between the menu bar and the island in its own place, and the least it keeps from the display's edges and the
    /// Dock wherever it's dragged.
    public static let margin: CGFloat = 8
    /// How near the display's middle a dragged island is pulled onto it, as near as widgets snap in the editor.
    public static let snapDistance = LayoutSpace.snapDistance

    public init(screen: CGRect, visible: CGRect) {
        self.screen = screen
        self.visible = visible
    }

    /// Where the island can go. Its own place is along the top.
    private var area: CGRect { visible.insetBy(dx: Self.margin, dy: Self.margin) }

    /// Its own place: centred on the display, a little under the menu bar, or under the top of the screen while the
    /// menu bar hides itself.
    public func home(size: CGSize) -> CGRect {
        CGRect(x: (screen.midX - size.width / 2).rounded(), y: (area.maxY - size.height).rounded(),
               width: size.width, height: size.height)
    }

    /// At `position`, or in its own place for `nil`, and never off the display, even after it changed size.
    public func frame(size: CGSize, at position: IslandPosition?) -> CGRect {
        guard let position else { return home(size: size) }
        let center = CGPoint(x: screen.minX + position.x * screen.width, y: screen.maxY - position.y * screen.height)
        return kept(CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height))
    }

    /// Where an island dragged to `frame` goes: on the display, and onto its middle line when it's near, while
    /// `snapping`.
    public func dragged(_ frame: CGRect, snapping: Bool) -> CGRect {
        var frame = frame
        if snapping, abs(frame.midX - screen.midX) <= Self.snapDistance {
            frame.origin.x = screen.midX - frame.width / 2
        }
        return kept(frame)
    }

    /// What to save for an island left at `frame` on this display.
    public func position(of frame: CGRect, on display: DisplayID?) -> IslandPosition {
        IslandPosition(display: display, x: (frame.midX - screen.minX) / screen.width, y: (screen.maxY - frame.midY) / screen.height)
    }

    public func isHome(_ frame: CGRect) -> Bool {
        let home = home(size: frame.size)
        return abs(frame.minX - home.minX) < 0.5 && abs(frame.minY - home.minY) < 0.5
    }

    /// Inside `area`, on whole points.
    private func kept(_ frame: CGRect) -> CGRect {
        let x = min(max(frame.minX, area.minX), area.maxX - frame.width)
        let y = min(max(frame.minY, area.minY), area.maxY - frame.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: frame.width, height: frame.height)
    }
}
