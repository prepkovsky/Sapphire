import AppKit
import SapphireCore

/// A display as the layouts see it. Layout frames have their origin at the screen's top left; AppKit's screen
/// coordinates at the bottom left of the main display.
extension NSScreen {
    func windowFrame(for layoutFrame: CGRect) -> CGRect {
        CGRect(x: frame.minX + layoutFrame.minX, y: frame.maxY - layoutFrame.maxY,
               width: layoutFrame.width, height: layoutFrame.height)
    }

    func layoutFrame(for windowFrame: CGRect) -> CGRect {
        CGRect(x: windowFrame.minX - frame.minX, y: frame.maxY - windowFrame.maxY,
               width: windowFrame.width, height: windowFrame.height)
    }

    /// On the lock screen, the clock and the login are kept clear; on the desktop, the menu bar and the Dock.
    func layoutSpace(for surface: Surface) -> LayoutSpace {
        switch surface {
        case .lockScreen: .lockScreen(size: frame.size)
        case .desktop: .desktop(size: frame.size, visibleArea: layoutFrame(for: visibleFrame))
        }
    }
}
