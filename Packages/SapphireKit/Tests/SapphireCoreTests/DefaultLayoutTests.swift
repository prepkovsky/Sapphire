import CoreGraphics
import Testing
@testable import SapphireCore

struct DefaultLayoutTests {
    /// 13-inch, 14-inch and 16-inch MacBooks at their default scaling, and a 27-inch display.
    static let screens = [CGSize(width: 1280, height: 800), CGSize(width: 1470, height: 956),
                          CGSize(width: 1728, height: 1117), CGSize(width: 2560, height: 1440)]

    @Test(arguments: screens)
    func lockScreenWidgetsStayClearOfTheClockAndLogin(screen: CGSize) {
        let layout = DefaultLayouts.lockScreen
        let (geometry, blocked) = GridGeometry.forSurface(layout, in: screen, safeZones: LockScreenSafeZones.rects(in: screen))
        #expect(geometry.cellSize == SurfaceMetrics.preferredCellSize)
        #expect(layout.normalized(blocked: blocked).widgets.count == layout.widgets.count)
        for widget in layout.widgets {
            for zone in LockScreenSafeZones.rects(in: screen) {
                #expect(!geometry.frame(of: widget).intersects(zone))
            }
        }
    }

    @Test func defaultLayoutsKeepEveryWidget() {
        #expect(DefaultLayouts.lockScreen.widgets.count == 3)
        #expect(DefaultLayouts.desktop.widgets.count == 4)
    }

    @Test func mediumWidgetsMatchTheSystemNowPlayingControls() {
        let geometry = GridGeometry(bounds: CGRect(x: 0, y: 0, width: 2000, height: 2000), columns: 2, rows: 1,
                                    preferredCellSize: SurfaceMetrics.preferredCellSize, spacing: SurfaceMetrics.spacing)
        #expect(geometry.frame(at: GridPosition(column: 0, row: 0), span: WidgetSize.medium.span).size == CGSize(width: 368, height: 176))
    }
}
