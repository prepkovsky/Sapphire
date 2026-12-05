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

    /// Every change, to undo and redo from the editor: changes made anywhere, such as arranging on the lock screen,
    /// so that undoing one never skips over another.
    @ObservationIgnored let undoManager = UndoManager()
    /// What Undo and Redo would take back or do again, as "Move Clock", or `nil` if there's nothing.
    private(set) var undoName: String?
    private(set) var redoName: String?
    /// The last change undone or redone, for the editor to show where it was.
    private(set) var reverted: Reverted?

    struct Reverted: Equatable {
        /// Counts them, so the same change undone twice is a change too.
        let count: Int
        let target: LayoutTarget
        let widget: WidgetInstance.ID?
    }

    @ObservationIgnored private let store: LayoutStore
    @ObservationIgnored private var handlers: [(Surface) -> Void] = []
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    @ObservationIgnored private var undoObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var coalescing = UndoCoalescing<LayoutEdit.Key>()
    /// How many `asOneStep` calls are under way, and whether the step they make has had a change yet.
    @ObservationIgnored private var stepDepth = 0
    @ObservationIgnored private var stepIsOpen = false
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
        undoManager.levelsOfUndo = 100
        // Each change is a step of its own (or part of `asOneStep`), rather than whatever one pass of the run loop
        // did, which isn't closed until the next event when a change comes from a task.
        undoManager.groupsByEvent = false
        undoObservers = [NSNotification.Name.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange]
            .map { name in
                // Posted on the main thread, as the undo manager is only used there. Heard at once, so the toolbar
                // is right in the same pass.
                NotificationCenter.default.addObserver(forName: name, object: undoManager, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.undoChanged() }
                }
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

    /// Applies `change` to the layout `target` shows, which returns whether it changed anything, then saves, keeps
    /// it to undo and tells the surfaces.
    @discardableResult
    func update(_ target: LayoutTarget, as edit: LayoutEdit, _ change: (inout SurfaceLayout) -> Bool) -> Bool {
        let before = document.layout(for: target)
        var layout = before
        guard change(&layout), layout != before else { return false }
        let earlier = document
        document.setLayout(layout, for: target)
        recordUndo(of: edit, on: target, from: earlier)
        didChange([target.surface])
        return true
    }

    /// For changes to a surface on every display at once, such as giving a display widgets of its own. `target` is
    /// where the editor goes to show it when it's undone.
    func updateDocument(_ target: LayoutTarget, as edit: LayoutEdit, _ change: (inout LayoutDocument) -> Void) {
        var changed = document
        change(&changed)
        guard changed != document else { return }
        let earlier = document
        document = changed
        recordUndo(of: edit, on: target, from: earlier)
        didChange(Surface.allCases.filter { changed.differs(from: earlier, on: $0) })
    }

    private func didChange(_ surfaces: [Surface]) {
        guard !surfaces.isEmpty else { return }
        save()
        for surface in surfaces {
            for handler in handlers { handler(surface) }
        }
    }

    // MARK: Undo

    func undo() {
        if undoManager.canUndo { undoManager.undo() }
    }

    func redo() {
        if undoManager.canRedo { undoManager.redo() }
    }

    /// Makes the changes `changes` makes one step to undo, named after the last of them, such as a setup used on
    /// both surfaces.
    func asOneStep(_ changes: () -> Void) {
        // The step begins with its first change, so one that changes nothing leaves nothing to undo.
        stepDepth += 1
        changes()
        stepDepth -= 1
        if stepDepth == 0, stepIsOpen {
            stepIsOpen = false
            undoManager.endUndoGrouping()
        }
    }

    /// Keeps the layouts as they were to go back to, unless this change carries on the one before (`LayoutEdit.key`).
    private func recordUndo(of edit: LayoutEdit, on target: LayoutTarget, from earlier: LayoutDocument) {
        guard coalescing.startsStep(for: edit.key, at: ProcessInfo.processInfo.systemUptime) else { return }
        registerRevert(to: earlier, named: edit.name, target: target, widget: edit.widget)
    }

    private func registerRevert(to earlier: LayoutDocument, named name: String, target: LayoutTarget,
                                widget: WidgetInstance.ID?) {
        // A group is open already in a step `asOneStep` began, and may be while undoing or redoing.
        let opensGroup = undoManager.groupingLevel == 0
        if opensGroup { undoManager.beginUndoGrouping() }
        undoManager.registerUndo(withTarget: self) { model in
            model.revert(to: earlier, named: name, target: target, widget: widget)
        }
        undoManager.setActionName(name)
        guard opensGroup else { return }
        if stepDepth > 0 {
            stepIsOpen = true
        } else {
            undoManager.endUndoGrouping()
        }
    }

    /// Puts the layouts back as they were, keeping them as they are now to redo (or, when redoing, to undo again).
    private func revert(to earlier: LayoutDocument, named name: String, target: LayoutTarget, widget: WidgetInstance.ID?) {
        let current = document
        registerRevert(to: current, named: name, target: target, widget: widget)
        coalescing.reset()
        document = earlier
        didChange(Surface.allCases.filter { earlier.differs(from: current, on: $0) })
        reverted = Reverted(count: (reverted?.count ?? 0) + 1, target: target, widget: widget)
    }

    private func undoChanged() {
        let undoName = undoManager.canUndo ? undoManager.undoActionName : nil
        let redoName = undoManager.canRedo ? undoManager.redoActionName : nil
        if undoName != self.undoName { self.undoName = undoName }
        if redoName != self.redoName { self.redoName = redoName }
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

/// A change to the layouts as undo sees it.
struct LayoutEdit {
    /// What Undo and Redo call it, after their own word: "Undo Move Clock".
    var name: String
    /// Changes with the same key, each soon after the last, are undone together: a slider dragged, text typed, a
    /// widget nudged with the arrow keys. Without one, it's undone on its own.
    var key: Key?
    /// The widget it's about, selected again when it's undone or redone, if it's there.
    var widget: WidgetInstance.ID?

    init(_ name: String, key: Key? = nil, widget: WidgetInstance.ID? = nil) {
        self.name = name
        self.key = key
        self.widget = widget
    }

    enum Key: Hashable {
        case move(WidgetInstance.ID)
        case options(WidgetInstance.ID)
        case corners(WidgetInstance.ID)
        case background(WidgetInstance.ID)
        case theme(Surface)
    }
}
