import CoreGraphics

/// A point on a screen as fractions of its width and height from the top-left corner: (0.5, 0.5) is the middle.
/// Widgets are placed this way so a layout keeps its shape on screens of any size.
public struct RelativePoint: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A screen a layout is shown on, in points with the origin at its top left, and what widgets must keep clear of
/// there, such as the lock screen's clock and login. Widgets keep their size in points on every screen; only where
/// they sit scales.
public struct LayoutSpace: Hashable, Sendable {
    public var size: CGSize
    public var blocked: [CGRect]

    /// Widgets stay at least this far inside the screen's edges.
    public static let margin: CGFloat = 8
    /// How far in from the screen's edges guides line widgets up, and where new widgets go.
    public static let edgeInset: CGFloat = 32

    public init(size: CGSize, blocked: [CGRect] = []) {
        self.size = size
        self.blocked = blocked
    }

    /// A lock screen of `size`, with its clock and login blocked.
    public static func lockScreen(size: CGSize) -> LayoutSpace {
        LayoutSpace(size: size, blocked: LockScreenSafeZones.rects(in: size))
    }

    public var bounds: CGRect { CGRect(origin: .zero, size: size) }

    public func frame(of widget: WidgetInstance) -> CGRect {
        frame(of: widget.size, at: widget.center)
    }

    /// Lands on whole points, so the windows are sharp.
    public func frame(of size: WidgetSize, at center: RelativePoint) -> CGRect {
        let points = size.points
        return CGRect(x: (center.x * self.size.width - points.width / 2).rounded(),
                      y: (center.y * self.size.height - points.height / 2).rounded(),
                      width: points.width, height: points.height)
    }

    public func center(of frame: CGRect) -> RelativePoint {
        RelativePoint(x: size.width > 0 ? frame.midX / size.width : 0.5,
                      y: size.height > 0 ? frame.midY / size.height : 0.5)
    }

    /// Whether a widget may be here as far as the screen goes: inside its edges and clear of what's blocked.
    /// Other widgets are `SurfaceLayout`'s concern.
    public func allows(_ frame: CGRect) -> Bool {
        bounds.insetBy(dx: Self.margin, dy: Self.margin).contains(frame) && !blocked.contains { $0.overlaps(frame) }
    }

    /// Where the top-left corner of something of `size` can go and stay on the screen.
    func cornerRange(for size: CGSize) -> (x: ClosedRange<CGFloat>, y: ClosedRange<CGFloat>)? {
        let maxX = self.size.width - Self.margin - size.width, maxY = self.size.height - Self.margin - size.height
        guard maxX >= Self.margin, maxY >= Self.margin else { return nil }
        return (Self.margin...maxX, Self.margin...maxY)
    }
}

// MARK: Alignment guides

/// A widget's frame after snapping, and the lines it lined up with, for the editor to draw.
public struct SnapResult: Equatable, Sendable {
    public var frame: CGRect
    /// x positions of vertical lines.
    public var verticalGuides: [CGFloat]
    /// y positions of horizontal lines.
    public var horizontalGuides: [CGFloat]

    public init(frame: CGRect, verticalGuides: [CGFloat] = [], horizontalGuides: [CGFloat] = []) {
        self.frame = frame
        self.verticalGuides = verticalGuides
        self.horizontalGuides = horizontalGuides
    }
}

extension LayoutSpace {
    /// How close, in points, an edge or centre has to come to something before it snaps there.
    public static let snapDistance: CGFloat = 8

    /// Moves `frame` by up to `snapDistance` on each axis, so its edges or centre line up with another widget's,
    /// the middle of the screen or its inset edges, or sit the standard gap from a neighbour. Each axis snaps to
    /// whatever is nearest.
    public func snap(_ frame: CGRect, to others: [CGRect]) -> SnapResult {
        let gap = SurfaceMetrics.spacing
        let x = Self.nearest(
            edges: (frame.minX, frame.midX, frame.maxX),
            leading: [Self.edgeInset] + others.flatMap { [$0.minX, $0.maxX + gap] },
            middle: [size.width / 2] + others.map(\.midX),
            trailing: [size.width - Self.edgeInset] + others.flatMap { [$0.maxX, $0.minX - gap] })
        let y = Self.nearest(
            edges: (frame.minY, frame.midY, frame.maxY),
            leading: [Self.edgeInset] + others.flatMap { [$0.minY, $0.maxY + gap] },
            middle: [size.height / 2] + others.map(\.midY),
            trailing: [size.height - Self.edgeInset] + others.flatMap { [$0.maxY, $0.minY - gap] })
        return SnapResult(frame: frame.offsetBy(dx: x?.shift ?? 0, dy: y?.shift ?? 0),
                          verticalGuides: x.map { [$0.line] } ?? [],
                          horizontalGuides: y.map { [$0.line] } ?? [])
    }

    /// The smallest shift within `snapDistance` that puts an edge or the centre on a line meant for it.
    private static func nearest(edges: (leading: CGFloat, middle: CGFloat, trailing: CGFloat),
                                leading: [CGFloat], middle: [CGFloat], trailing: [CGFloat]) -> (shift: CGFloat, line: CGFloat)? {
        let pairs = leading.map { (edges.leading, $0) } + middle.map { (edges.middle, $0) } + trailing.map { (edges.trailing, $0) }
        return pairs
            .map { edge, line in (shift: line - edge, line: line) }
            .filter { abs($0.shift) <= snapDistance }
            .min { abs($0.shift) < abs($1.shift) }
    }
}

extension CGRect {
    /// Whether the two share any area. Touching edges don't count.
    public func overlaps(_ other: CGRect) -> Bool {
        !intersection(other).isEmpty
    }
}
