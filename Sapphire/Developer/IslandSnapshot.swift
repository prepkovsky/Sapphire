#if DEBUG
import AppKit
import NowPlayingKit
import OSLog
import SapphireCore
import SapphireWidgets
import SwiftUI

/// Saves the Now Playing island as a PNG without a screenshot, under a light menu bar with a notch drawn in, as it
/// sits on the main display. Post the distributed notification `dev.patrikrepkovsky.sapphire.debug.islandSnapshot`
/// with a JSON string as its object, such as `{"path": "/tmp/island.png", "scale": 2}`. It shows what's playing
/// now; `"lyric": "A line"` shows lyrics, that line, without looking any up, if what's playing is music; `"theme": "Glass"` draws it in a built-in
/// theme instead of its own; `"settings": true` draws the island's Settings tab instead. With `"opensPlayingApp": true` instead of a path, it does what a click on the island does; `"togglesLyrics": true`, what a click on its lyrics button does; `"dragsBy": [x, y]`, what dragging it that many points right and up, then letting go, does. Debug builds only.
final class IslandSnapshot: NSObject {
    private struct Request: Decodable {
        var path: String?
        var scale: Double?
        var lyric: String?
        var theme: String?
        var settings: Bool?
        var opensPlayingApp: Bool?
        var togglesLyrics: Bool?
        var dragsBy: [Double]?
    }

    private static let name = Notification.Name("dev.patrikrepkovsky.sapphire.debug.islandSnapshot")
    private let widgets: WidgetServices
    private let island: IslandHost
    private let themes: ThemeLibrary
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "IslandSnapshot")

    init(widgets: WidgetServices, island: IslandHost, themes: ThemeLibrary) {
        self.widgets = widgets
        self.island = island
        self.themes = themes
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
        if request.togglesLyrics == true { island.showsLyrics.toggle() }
        if let distance = request.dragsBy, distance.count == 2 {
            island.drag(.moved(CGSize(width: distance[0], height: distance[1])))
            island.drag(.ended)
        }
        if let path = request.path { Task { await take(request, path: path) } }
    }

    private func take(_ request: Request, path: String) async {
        guard let screen = NSScreen.screens.first else { return }
        if request.settings == true {
            let settings = IslandSettingsView().environment(island).environment(themes).widgetServices(widgets).background(.background)
            await save(AnyView(settings), size: CGSize(width: 560, height: 680), to: path, scale: request.scale ?? 2)
            return
        }
        let theme = request.theme.flatMap { name in NamedTheme.builtIn.first { $0.name == name }?.theme } ?? island.theme
        let offersLyrics = widgets.nowPlaying.snapshot?.isMusic ?? true
        let frame = IslandHost.frame(on: screen, showsLyrics: request.lyric != nil && offersLyrics)
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        let notch = screen.safeAreaInsets.top > 0
            ? screen.frame.width - (screen.auxiliaryTopLeftArea?.width ?? 0) - (screen.auxiliaryTopRightArea?.width ?? 0) : 0
        let margin: CGFloat = 40
        let canvas = CGSize(width: frame.width + 2 * margin, height: screen.frame.maxY - frame.minY + margin)
        let view = ZStack(alignment: .top) {
            Color(white: 0.86)
            Color(white: 0.96).frame(height: menuBar)
            if notch > 0 {
                UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9).fill(.black)
                    .frame(width: notch, height: screen.safeAreaInsets.top)
            }
            NowPlayingIsland(theme: theme, showsBassChart: false, showsLyrics: request.lyric != nil, offersLyrics: offersLyrics,
                             previewLyric: request.lyric)
                .frame(width: frame.width, height: frame.height)
                .shadow(color: .black.opacity(NowPlayingIsland.castsShadow(theme) ? 0.3 : 0), radius: 10, y: 4)
                .padding(.top, screen.frame.maxY - frame.maxY)
        }
        .frame(width: canvas.width, height: canvas.height)
        .widgetServices(widgets)
        await save(AnyView(view), size: canvas, to: path, scale: request.scale ?? 2)
    }

    private func save(_ view: AnyView, size canvas: CGSize, to path: String, scale: Double) async {
        let hostingView = NSHostingView(rootView: view)
        hostingView.frame = CGRect(origin: .zero, size: canvas)
        let window = OffscreenWindow(contentRect: hostingView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        window.orderFrontRegardless()
        // Long enough for a colour from the artwork to fade in.
        try? await Task.sleep(for: .seconds(1.5))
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
