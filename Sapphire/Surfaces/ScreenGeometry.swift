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

    /// What the display shows on `surface`: its own widgets, or the shared ones.
    func layoutTarget(for surface: Surface) -> LayoutTarget {
        LayoutTarget(surface: surface, display: displayID)
    }

    /// The display's UUID, which stays the same when it's plugged in again, unlike its number. `nil` for one
    /// macOS gives no UUID, which then shows the shared layouts.
    var displayID: DisplayID? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid)
        else { return nil }
        return DisplayID(rawValue: string as String)
    }
}

/// A connected display, as the editor lists it.
struct DisplayInfo: Identifiable, Hashable {
    let id: DisplayID
    let name: String
    /// The one with the menu bar, which the shared layouts are made on.
    let isMain: Bool
    let spaces: [Surface: LayoutSpace]

    init(id: DisplayID, name: String, isMain: Bool, spaces: [Surface: LayoutSpace]) {
        self.id = id
        self.name = name
        self.isMain = isMain
        self.spaces = spaces
    }

    init?(_ screen: NSScreen, isMain: Bool) {
        guard let id = screen.displayID else { return nil }
        self.init(id: id, name: screen.localizedName, isMain: isMain,
                  spaces: Dictionary(uniqueKeysWithValues: Surface.allCases.map { ($0, screen.layoutSpace(for: $0)) }))
    }

    /// Every connected display, the main one first.
    static var connected: [DisplayInfo] {
        var displays = NSScreen.screens.enumerated().compactMap { index, screen in DisplayInfo(screen, isMain: index == 0) }
        #if DEBUG
        if let pretend = PretendDisplay.info { displays.append(pretend) }
        #endif
        return displays
    }
}
