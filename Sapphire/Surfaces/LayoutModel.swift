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

    @ObservationIgnored private let store: LayoutStore
    @ObservationIgnored private var handlers: [(Surface) -> Void] = []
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

    /// Applies `change`, which returns whether it changed anything, then saves and tells the surfaces.
    @discardableResult
    func update(_ surface: Surface, _ change: (inout SurfaceLayout) -> Bool) -> Bool {
        var layout = document[surface]
        guard change(&layout), layout != document[surface] else { return false }
        document[surface] = layout
        save()
        for handler in handlers { handler(surface) }
        return true
    }

    /// The main display as widgets are placed on it: on the lock screen, with the clock and login kept clear, and
    /// on the desktop, the menu bar and the Dock. Other displays nudge or leave out whatever doesn't fit when they
    /// show the layout.
    func space(on surface: Surface) -> LayoutSpace {
        Self.mainScreen?.layoutSpace(for: surface) ?? LayoutSpace(size: Self.mainScreenSize)
    }

    /// The surface's widgets where the main display shows them.
    func shown(on surface: Surface) -> SurfaceLayout {
        document[surface].shown(in: space(on: surface))
    }

    static var mainScreenSize: CGSize {
        mainScreen?.frame.size ?? CGSize(width: 1470, height: 956)
    }

    /// The display with the menu bar, which layouts are made on. Not `NSScreen.main`, which follows the key window
    /// from display to display.
    static var mainScreen: NSScreen? {
        NSScreen.screens.first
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
