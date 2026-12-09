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
/// theme instead of its own; `"settings": true` draws the island's Settings tab instead. With `"opensPlayingApp": true` instead of a path, it does what a click on the island does; `"togglesLyrics": true`, what a click on its lyrics button does; `"dragsBy": [x, y]`, what dragging it that many points right and up, then letting go, does.
///
/// The pinned note: `"note": "Text"` draws the note's island instead, `"editing": true` with its text field, and `"hovered": true` with the blue switch button, and the put-back button with `"moved": true`. On the real island, `"writesNote"`, `"editsNote"`, `"savesNote"`, `"cancelsNote"`, `"unpinsNote"`, `"pinsNoteAgain"`, `"deletesNote"` and `"switches"` (each `true`) do what the menu and the island's buttons do; `"types": "Text"` types into the island's window, and `"presses": "return"` or `"escape"` presses that key; `"clicksAt": [x, y]` clicks that many points from the island's top left corner. `"live": "/tmp/live.png"` saves the island on screen now, and `"reports": true` logs what it shows. They run in that order, a moment apart, so the island can catch up between them. Debug builds only.
///
/// Pictures come from `cacheDisplay`, which leaves out SwiftUI's filters: a monochrome island shows in colour. To see
/// the grey, draw the island with `isPreview: true` through `ImageRenderer`, which has no AppKit views to leave blank.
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
        var note: String?
        var editing: Bool?
        var hovered: Bool?
        var moved: Bool?
        var writesNote: Bool?
        var editsNote: Bool?
        var types: String?
        var presses: String?
        var clicksAt: [Double]?
        var savesNote: Bool?
        var cancelsNote: Bool?
        var unpinsNote: Bool?
        var pinsNoteAgain: Bool?
        var deletesNote: Bool?
        var switches: Bool?
        var live: String?
        var reports: Bool?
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
        Task { await act(request) }
    }

    /// Does what was asked of the real island, step by step, a moment apart.
    private func act(_ request: Request) async {
        let steps: [(Bool, () -> Void)] = [
            (request.writesNote == true, { self.island.writeNote() }),
            (request.editsNote == true, { self.island.editNote() }),
            (request.types != nil, { self.type(request.types ?? "") }),
            (request.presses != nil, { self.press(request.presses ?? "") }),
            (request.clicksAt?.count == 2, { self.click(at: CGPoint(x: request.clicksAt![0], y: request.clicksAt![1])) }),
            (request.savesNote == true, { self.island.saveNote() }),
            (request.cancelsNote == true, { self.island.cancelNote() }),
            (request.unpinsNote == true, { self.island.unpinNote() }),
            (request.pinsNoteAgain == true, { self.island.pinNoteAgain() }),
            (request.deletesNote == true, { self.island.deleteNote() }),
            (request.switches == true, { self.island.switchIsland() }),
        ]
        for (asked, step) in steps where asked {
            step()
            try? await Task.sleep(for: .milliseconds(400))
        }
        if let live = request.live { await saveLive(to: live, scale: request.scale ?? 2) }
        if request.reports == true { report() }
    }

    /// As if typed on the keyboard, into whatever in the island's window has the keyboard.
    private func type(_ text: String) {
        for character in text { send(key: String(character), code: 0) }
    }

    private func press(_ key: String) {
        switch key {
        case "return": send(key: "\r", code: 36)
        case "escape": send(key: "\u{1b}", code: 53)
        default: log.error("Unknown key \(key, privacy: .public)")
        }
    }

    private func send(key: String, code: UInt16) {
        guard let panel = island.panelForTesting else {
            log.error("No island to type into")
            return
        }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, characters: key,
                                               charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)
            else { continue }
            panel.sendEvent(event)
        }
    }

    /// A click, from the top left corner of the island, as the mouse would make it.
    private func click(at point: CGPoint) {
        guard let panel = island.panelForTesting else {
            log.error("No island to click")
            return
        }
        let location = CGPoint(x: point.x, y: panel.frame.height - point.y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
            else { continue }
            panel.sendEvent(event)
        }
    }

    private func report() {
        let panel = island.panelForTesting
        let responder = panel?.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "none"
        let frame = panel.map { NSStringFromRect($0.frame) } ?? "none"
        log.notice("""
            Island: shown=\(self.island.shown?.rawValue ?? "none", privacy: .public) canSwitch=\(self.island.canSwitch, privacy: .public) \
            writing=\(self.island.isWritingNote, privacy: .public) note=\(self.island.note.map { "\($0.isPinned ? "pinned" : "unpinned") \($0.text)" } ?? "none", privacy: .public) \
            key=\(panel?.isKeyWindow ?? false, privacy: .public) takes=\(panel?.takesKeyboard ?? false, privacy: .public) can=\(panel?.canBecomeKey ?? false, privacy: .public) responder=\(responder, privacy: .public) appKey=\(NSApp.keyWindow.map { $0 === panel } ?? false, privacy: .public) appActive=\(NSApp.isActive, privacy: .public) frame=\(frame, privacy: .public) \
            alpha=\(panel?.alphaValue ?? 0, privacy: .public) frontApp=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none", privacy: .public)
            """)
    }

    /// The island on screen as it is now, drawn again from its window's views.
    private func saveLive(to path: String, scale: Double) async {
        guard let view = island.panelForTesting?.contentView else {
            log.error("No island on screen to save")
            return
        }
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale),
                                            pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return }
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        do {
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            log.notice("Saved the island on screen to \(path, privacy: .public)")
        } catch {
            log.error("Couldn't save the island on screen: \(String(describing: error), privacy: .public)")
        }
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
        let frame = IslandHost.frame(on: screen, showsLyrics: request.note == nil && request.lyric != nil && offersLyrics)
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
            Group {
                if let note = request.note {
                    NoteIsland(theme: theme, text: note, isEditing: request.editing == true, draft: .constant(note),
                               isMoved: request.moved == true, onSwitch: request.hovered == true ? {} : nil)
                } else {
                    NowPlayingIsland(theme: theme, showsBassChart: false, showsLyrics: request.lyric != nil, offersLyrics: offersLyrics,
                                     previewLyric: request.lyric, isMoved: request.moved == true,
                                     onSwitch: request.hovered == true ? {} : nil)
                }
            }
                .environment(\.islandShowsCornerButtons, request.hovered == true)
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
