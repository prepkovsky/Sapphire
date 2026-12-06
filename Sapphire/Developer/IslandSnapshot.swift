#if DEBUG
import AppKit
import OSLog
import SapphireWidgets
import SwiftUI

/// Saves the Now Playing island as a PNG without a screenshot, under a light menu bar with a notch drawn in, as it
/// sits on the main display. Post the distributed notification `dev.patrikrepkovsky.sapphire.debug.islandSnapshot`
/// with a JSON string as its object, such as `{"path": "/tmp/island.png", "scale": 2}`. It shows what's playing
/// now; `"lyric": "A line"` shows lyrics, that line, without looking any up. With `"opensPlayingApp": true` instead of a path, it does what a click on the island does. Debug builds only.
final class IslandSnapshot: NSObject {
    private struct Request: Decodable {
        var path: String?
        var scale: Double?
        var lyric: String?
        var opensPlayingApp: Bool?
    }

    private static let name = Notification.Name("dev.patrikrepkovsky.sapphire.debug.islandSnapshot")
    private let widgets: WidgetServices
    private let island: IslandHost
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "IslandSnapshot")

    init(widgets: WidgetServices, island: IslandHost) {
        self.widgets = widgets
        self.island = island
        super.init()
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(requested(_:)), name: Self.name,
                                                            object: nil, suspensionBehavior: .deliverImmediately)
    }

    @objc private func requested(_ notification: Notification) {
        guard let json = notification.object as? String,
              let request = try? JSONDecoder().decode(Request.self, from: Data(json.utf8))
        else {
            log.error("Snapshot request without a readable object")
            return
        }
        if request.opensPlayingApp == true { island.openPlayingApp() }
        if let path = request.path { Task { await take(request, path: path) } }
    }

    private func take(_ request: Request, path: String) async {
        guard let screen = NSScreen.screens.first else { return }
        let island = IslandHost.frame(on: screen, showsLyrics: request.lyric != nil)
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        let notch = screen.safeAreaInsets.top > 0
            ? screen.frame.width - (screen.auxiliaryTopLeftArea?.width ?? 0) - (screen.auxiliaryTopRightArea?.width ?? 0) : 0
        let margin: CGFloat = 40
        let canvas = CGSize(width: island.width + 2 * margin, height: screen.frame.maxY - island.minY + margin)
        let view = ZStack(alignment: .top) {
            Color(white: 0.86)
            Color(white: 0.96).frame(height: menuBar)
            if notch > 0 {
                UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9).fill(.black)
                    .frame(width: notch, height: screen.safeAreaInsets.top)
            }
            NowPlayingIsland(showsBassChart: false, showsLyrics: request.lyric != nil, previewLyric: request.lyric) {}
                .frame(width: island.width, height: island.height)
                .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                .padding(.top, screen.frame.maxY - island.maxY)
        }
        .frame(width: canvas.width, height: canvas.height)
        .widgetServices(widgets)

        let hostingView = NSHostingView(rootView: view)
        hostingView.frame = CGRect(origin: .zero, size: canvas)
        let window = OffscreenWindow(contentRect: hostingView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        window.orderFrontRegardless()
        // Long enough for the appearing spring to settle.
        try? await Task.sleep(for: .seconds(1.5))
        let scale = request.scale ?? 2
        if let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas.width * scale), pixelsHigh: Int(canvas.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            bitmap.size = canvas
            hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
            do {
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                log.notice("Saved the island to \(path, privacy: .public)")
            } catch {
                log.error("Couldn't save the snapshot: \(String(describing: error), privacy: .public)")
            }
        }
        window.contentView = nil
        window.close()
    }
}

/// Stays where it's put, even off every screen.
private final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
#endif
