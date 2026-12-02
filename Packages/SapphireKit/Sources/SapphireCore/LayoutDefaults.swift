import CoreGraphics

/// Sizes shared by every surface, so a widget looks the same on the lock screen and the desktop.
public enum SurfaceMetrics {
    /// The side of a small widget. A medium one is then 368 × 176 pt, the size of the Now Playing controls macOS
    /// shows on the lock screen.
    public static let unit: CGFloat = 176
    /// The gap inside a widget size between its units, and the gap guides suggest between widgets.
    public static let spacing: CGFloat = 16
}

/// What macOS draws on the lock screen that widgets must never cover.
public enum LockScreenSafeZones {
    /// The date and time at the top, and the avatar and password field at the bottom, in coordinates with their
    /// origin at the top left of a screen of `size`. Measured on macOS 27 on a 14-inch MacBook, with some room
    /// to spare: the clock ends about 190 pt down, the login starts about 170 pt up.
    public static func rects(in size: CGSize) -> [CGRect] {
        [
            CGRect(x: size.width / 2 - 230, y: 0, width: 460, height: 215),
            CGRect(x: size.width / 2 - 180, y: size.height - 205, width: 360, height: 205),
        ]
    }
}

/// What a new user sees before changing anything. Centres were worked out on a 14-inch MacBook (1470 × 956 pt).
public enum DefaultLayouts {
    public static var document: LayoutDocument {
        LayoutDocument(lockScreen: lockScreen, desktop: desktop)
    }

    /// Clear of the clock and the login: Now Playing on the left, the date and battery on the right.
    public static var lockScreen: SurfaceLayout {
        SurfaceLayout(widgets: [
            WidgetInstance(kind: "nowPlaying", size: .large, center: RelativePoint(x: 0.2388, y: 0.5)),
            WidgetInstance(kind: "date", size: .small, center: RelativePoint(x: 0.6959, y: 0.3996)),
            WidgetInstance(kind: "battery", size: .small, center: RelativePoint(x: 0.8265, y: 0.3996)),
        ])
    }

    /// In the top-left corner.
    public static var desktop: SurfaceLayout {
        SurfaceLayout(widgets: [
            WidgetInstance(kind: "clock", size: .medium, center: RelativePoint(x: 0.1735, y: 0.1987)),
            WidgetInstance(kind: "date", size: .small, center: RelativePoint(x: 0.3694, y: 0.1987)),
            WidgetInstance(kind: "nowPlaying", size: .medium, center: RelativePoint(x: 0.1735, y: 0.3996)),
            WidgetInstance(kind: "battery", size: .small, center: RelativePoint(x: 0.3694, y: 0.3996)),
        ])
    }
}
