import CoreGraphics

/// Sizes shared by every surface, so a widget looks the same on the lock screen and the desktop.
public enum SurfaceMetrics {
    /// A medium widget is then 368 × 176 pt, the size of the Now Playing controls macOS shows on the lock screen.
    public static let preferredCellSize: CGFloat = 176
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

/// What a new user sees before changing anything.
public enum DefaultLayouts {
    public static var document: LayoutDocument {
        LayoutDocument(lockScreen: lockScreen, desktop: desktop)
    }

    /// Clear of the clock and the login, and beside macOS's own Now Playing controls rather than over them.
    public static var lockScreen: WidgetGrid {
        WidgetGrid(columns: 6, rows: 4, widgets: [
            WidgetInstance(kind: "nowPlaying", size: .large, position: GridPosition(column: 0, row: 1)),
            WidgetInstance(kind: "date", size: .small, position: GridPosition(column: 4, row: 1)),
            WidgetInstance(kind: "battery", size: .small, position: GridPosition(column: 5, row: 1)),
        ])
    }

    public static var desktop: WidgetGrid {
        WidgetGrid(columns: 7, rows: 4, widgets: [
            WidgetInstance(kind: "clock", size: .medium, position: GridPosition(column: 0, row: 0)),
            WidgetInstance(kind: "date", size: .small, position: GridPosition(column: 2, row: 0)),
            WidgetInstance(kind: "nowPlaying", size: .medium, position: GridPosition(column: 0, row: 1)),
            WidgetInstance(kind: "battery", size: .small, position: GridPosition(column: 2, row: 1)),
        ])
    }
}

extension GridGeometry {
    /// The grid for a surface on a screen of `size`, with cells under `safeZones` blocked.
    public static func forSurface(_ layout: WidgetGrid, in size: CGSize, safeZones: [CGRect] = [])
        -> (geometry: GridGeometry, blocked: Set<GridPosition>) {
        let geometry = GridGeometry(bounds: CGRect(origin: .zero, size: size), layout: layout,
                                    preferredCellSize: SurfaceMetrics.preferredCellSize, spacing: SurfaceMetrics.spacing)
        let blocked = safeZones.reduce(into: Set<GridPosition>()) { $0.formUnion(geometry.cells(intersecting: $1)) }
        return (geometry, blocked)
    }
}
