import AppKit
import Observation
import OSLog
import SapphireCore

/// The widget layouts, loaded from `layouts.json` at launch and saved after every change.
@Observable
final class LayoutModel {
    private(set) var document: LayoutDocument
    /// Set when `layouts.json` came from a newer Sapphire. Changes then stay in memory, so going back a version
    /// never wipes the newer layout.
    private(set) var isReadOnly = false
    /// The displays connected now, the main one first, kept up to date for the editor.
    private(set) var displays = DisplayInfo.connected

    @ObservationIgnored private let store: LayoutStore
    @ObservationIgnored private var handlers: [(Surface) -> Void] = []
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    private static let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "Layouts")

    init(store: LayoutStore = .standard) {
        self.store = store
        var upgradedFrom: Int?
        switch store.load(screenSize: Self.mainScreenSize) {
        case .loaded(let document):
            self.document = document
        case .upgraded(let document, from: let version):
            self.document = document
            upgradedFrom = version
        case .missing:
            document = DefaultLayouts.document
        case .newerVersion(let version):
            document = DefaultLayouts.document
            isReadOnly = true
            Self.log.error("layouts.json is from a newer Sapphire (schema \(version, privacy: .public)); using defaults and leaving it alone")
        case .unreadable(let reason):
            document = DefaultLayouts.document
            Self.log.error("layouts.json is unreadable (\(reason, privacy: .public)); using defaults")
            do {
                let moved = try store.moveAside()
                Self.log.notice("Moved the unreadable file to \(moved.lastPathComponent, privacy: .public)")
            } catch {
                Self.log.error("Couldn't move the unreadable file aside: \(String(describing: error), privacy: .public)")
                isReadOnly = true
            }
        }
        if let upgradedFrom { finishUpgrade(from: upgradedFrom) }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.displaysChanged() }
        }
    }

    func displaysChanged() {
        let connected = DisplayInfo.connected
        if connected != displays { displays = connected }
    }

    /// Keeps a copy of the old file, then saves the converted layout over it. Without a copy, nothing is saved.
    private func finishUpgrade(from version: Int) {
        do {
            let backup = try store.backUp(version: version)
            Self.log.notice("Upgraded layouts.json from version \(version, privacy: .public); the old file is in \(backup.lastPathComponent, privacy: .public)")
            save()
        } catch {
            Self.log.error("Couldn't back up layouts.json before upgrading it: \(String(describing: error), privacy: .public)")
            isReadOnly = true
        }
    }

    /// Called after every change, with the surface that changed.
    func addHandler(_ handler: @escaping (Surface) -> Void) {
        handlers.append(handler)
    }

    /// Applies `change` to the layout `target` shows, which returns whether it changed anything, then saves and
    /// tells the surfaces.
    @discardableResult
    func update(_ target: LayoutTarget, _ change: (inout SurfaceLayout) -> Bool) -> Bool {
        let before = document.layout(for: target)
        var layout = before
        guard change(&layout), layout != before else { return false }
        document.setLayout(layout, for: target)
        didChange(target.surface)
        return true
    }

    /// For changes to a surface on every display at once, such as giving a display widgets of its own.
    func updateDocument(_ surface: Surface, _ change: (inout LayoutDocument) -> Void) {
        var changed = document
        change(&changed)
        guard changed != document else { return }
        document = changed
        didChange(surface)
    }

    private func didChange(_ surface: Surface) {
        save()
        for handler in handlers { handler(surface) }
    }

    /// The display as widgets are placed on it: on the lock screen, with the clock and login kept clear, and on the
    /// desktop, the menu bar and the Dock. The main display's for the shared layout, which other displays nudge or
    /// leave out whatever doesn't fit when they show it.
    func space(on target: LayoutTarget) -> LayoutSpace {
        // Read first, so views that ask are drawn again when displays change.
        let known = displays
        if let display = target.display {
            // The screen itself, in case this hears of a change after whoever is asking.
            if let screen = NSScreen.screens.first(where: { $0.displayID == display }) {
                return screen.layoutSpace(for: target.surface)
            }
            if let space = known.first(where: { $0.id == display })?.spaces[target.surface] { return space }
        }
        return Self.mainScreen?.layoutSpace(for: target.surface) ?? LayoutSpace(size: Self.mainScreenSize)
    }

    /// The widgets `target` shows, where its display shows them.
    func shown(on target: LayoutTarget) -> SurfaceLayout {
        document.layout(for: target).shown(in: space(on: target))
    }

    static var mainScreenSize: CGSize {
        mainScreen?.frame.size ?? CGSize(width: 1470, height: 956)
    }

    /// The display with the menu bar, which layouts are made on. Not `NSScreen.main`, which follows the key window
    /// from display to display.
    static var mainScreen: NSScreen? {
        NSScreen.screens.first
    }

    static var mainDisplayID: DisplayID? {
        mainScreen?.displayID
    }

    private func save() {
        guard !isReadOnly else { return }
        do {
            try store.save(document)
        } catch {
            Self.log.error("Couldn't save layouts.json: \(String(describing: error), privacy: .public)")
        }
    }
}
