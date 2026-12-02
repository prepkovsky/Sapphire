import CoreGraphics
import Testing
@testable import SapphireCore

struct DefaultLayoutTests {
    /// 13-inch, 14-inch and 16-inch MacBooks at their default scaling, and a 27-inch display.
    static let screens = [CGSize(width: 1280, height: 800), CGSize(width: 1470, height: 956),
                          CGSize(width: 1728, height: 1117), CGSize(width: 2560, height: 1440)]

    @Test(arguments: screens)
    func lockScreenWidgetsFitClearOfTheClockAndLogin(screen: CGSize) {
        let layout = DefaultLayouts.lockScreen
        #expect(layout.shown(in: .lockScreen(size: screen)).widgets.count == layout.widgets.count)
    }

    @Test(arguments: screens)
    func desktopWidgetsFit(screen: CGSize) {
        let layout = DefaultLayouts.desktop
        #expect(layout.shown(in: Self.desktop(screen)).widgets.count == layout.widgets.count)
    }

    @Test func fitExactlyOnTheScreenTheyWereMadeFor() {
        let screen = CGSize(width: 1470, height: 956)
        let lockScreen = DefaultLayouts.lockScreen, desktop = DefaultLayouts.desktop
        #expect(lockScreen.normalized(in: .lockScreen(size: screen)) == lockScreen)
        #expect(desktop.normalized(in: Self.desktop(screen)) == desktop)
    }

    /// Under a notched MacBook's 37 pt menu bar, with a Dock of 70 pt at the bottom.
    private static func desktop(_ screen: CGSize) -> LayoutSpace {
        .desktop(size: screen, visibleArea: CGRect(x: 0, y: 37, width: screen.width, height: screen.height - 37 - 70))
    }

    @Test func defaultLayoutsKeepEveryWidget() {
        #expect(DefaultLayouts.lockScreen.widgets.count == 3)
        #expect(DefaultLayouts.desktop.widgets.count == 4)
    }

    @Test func mediumWidgetsMatchTheSystemNowPlayingControls() {
        #expect(WidgetSize.medium.points == CGSize(width: 368, height: 176))
    }
}
