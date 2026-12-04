#if DEBUG
import AppKit
import OSLog
import SapphireCore
import SapphireWidgets
import SwiftUI

/// Saves the editor as a PNG without showing it, for checking how it looks where a screenshot can't be taken. Post
/// the distributed notification `dev.patrikrepkovsky.sapphire.debug.editorSnapshot` with a JSON string as its
/// object, such as `{"path": "/tmp/editor.png", "style": "maximal", "surface": "desktop", "selectsWidget": true}`.
/// The editor is drawn in a window far off every screen, which never becomes key, and closed once it's saved.
/// Debug builds only.
final class EditorSnapshot: NSObject {
    private struct Request: Decodable {
        var path: String
        var style: EditorStyle?
        var surface: Surface?
        var selectsWidget: Bool?
        var surfaceSettings: Bool?
        /// A display's UUID, or `pretend-display` for `PretendDisplay`. The main display if left out.
        var display: String?
        /// Gives that display widgets of its own on the surface first, as the display bar's button does. This
        /// changes the real layout, so copy `layouts.json` first and put it back after, with Sapphire quit.
        var givesOwnLayout: Bool?
        var width: Double?
        var height: Double?
        var dumpsViews: Bool?
        /// A setup or theme file: draws its import sheet instead of the editor.
        var importing: String?
        /// Draws the built-in setups instead of the editor, or with a name, that setup as it's picked.
        var gallery: String?
    }

    private static let name = Notification.Name("dev.patrikrepkovsky.sapphire.debug.editorSnapshot")
    private let editor: LayoutEditorWindow
    private let layouts: LayoutModel
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "EditorSnapshot")

    init(editor: LayoutEditorWindow, layouts: LayoutModel) {
        self.editor = editor
        self.layouts = layouts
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
        Task { await take(request) }
    }

    private func take(_ request: Request) async {
        let model = EditorModel()
        model.surface = request.surface ?? .lockScreen
        layouts.displaysChanged()
        if let display = request.display.map(DisplayID.init(rawValue:)) {
            model.display = display
            if request.givesOwnLayout == true, let info = layouts.displays.first(where: { $0.id == display }) {
                layouts.giveOwnLayout(to: info, on: model.surface)
            }
        }
        if request.selectsWidget == true {
            model.selection = layouts.document.layout(for: model.target).widgets.first?.id
            if request.surfaceSettings == true { model.showsSurfaceSettings = true }
        }
        let size = NSSize(width: request.width ?? 1280, height: request.height ?? 800)
        let window = OffscreenWindow(contentRect: NSRect(origin: .zero, size: size),
                                     styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                     backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.toolbarStyle = .unified
        window.title = "Sapphire"
        let hostingView: NSView
        if let gallery = request.gallery {
            let view: AnyView = if let item = BuiltInSetup.all.first(where: { $0.setup.name == gallery }) {
                AnyView(SetupImport(setup: item.setup, subtitle: item.summary, symbol: item.symbol, color: item.color, back: {}))
            } else {
                AnyView(SetupGallery())
            }
            let sheet = NSHostingView(rootView: editor.withEnvironment(view.background(.background)))
            window.setContentSize(sheet.fittingSize)
            hostingView = sheet
        } else if let importing = request.importing {
            do {
                let incoming = try Sharing.incoming(from: URL(fileURLWithPath: importing))
                let sheet = NSHostingView(rootView: editor.withEnvironment(ImportSheet(incoming: incoming, surface: model.surface)
                    .background(.background)))
                window.setContentSize(sheet.fittingSize)
                hostingView = sheet
            } catch {
                log.error("Couldn't read the file to import: \(error.message, privacy: .public)")
                return
            }
        } else {
            let editorView = NSHostingView(rootView: editor.content(editor: model, style: request.style))
            editorView.sceneBridgingOptions = [.toolbars, .title]
            hostingView = editorView
        }
        window.contentView = hostingView
        window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(2))
        let view = hostingView.superview ?? hostingView
        if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: bitmap)
            do {
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: request.path))
                log.notice("Saved the editor to \(request.path, privacy: .public)")
            } catch {
                log.error("Couldn't save the snapshot: \(String(describing: error), privacy: .public)")
            }
        }
        if request.dumpsViews == true { dump(view, depth: 0) }
        if let list = firstOutline(in: view) { save(list, to: request.path.replacingOccurrences(of: ".png", with: "-sidebar.png")) }
        window.contentView = nil
        window.close()
    }
}

extension EditorSnapshot {
    /// The sidebar's list, which comes first. Its backdrop draws black off screen, hiding the rows, so it's also saved
    /// on its own, as `<path>-sidebar.png`. Text and symbols straight on the sidebar still don't draw right there.
    fileprivate func firstOutline(in view: NSView) -> NSOutlineView? {
        if let outline = view as? NSOutlineView { return outline }
        for subview in view.subviews {
            if let outline = firstOutline(in: subview) { return outline }
        }
        return nil
    }

    /// Draws `view` over the window's background colour.
    fileprivate func save(_ view: NSView, to path: String) {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = NSImage(size: view.bounds.size)
        image.lockFocus()
        NSColor(white: 0.16, alpha: 1).setFill()
        view.bounds.fill()
        bitmap.draw(in: view.bounds)
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    /// Logs the views under `view`, to see what didn't draw.
    fileprivate func dump(_ view: NSView, depth: Int) {
        guard depth < 14 else { return }
        let indent = String(repeating: "  ", count: depth)
        log.notice("\(indent, privacy: .public)\(String(describing: type(of: view)), privacy: .public) \(NSStringFromRect(view.frame), privacy: .public) layer=\(view.wantsLayer) hidden=\(view.isHidden)")
        for subview in view.subviews { dump(subview, depth: depth + 1) }
    }
}

/// Stays where it's put, even off every screen.
private final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
#endif
