import AppKit
import NowPlayingKit
import OSLog
import SapphireCore
import SapphireWidgets
import SwiftUI

/// An island floating just under the menu bar of the main display, or wherever it's dragged, over every window,
/// full-screen apps included, and on every Space. It shows one of two islands, in one window and one theme:
///
/// - Now Playing (`NowPlayingIsland`), while a song or video is loaded, playing or paused; a click opens the app
///   playing it, and while that app is in front, it steps aside. Off until turned on.
/// - A note pinned from the menu (`NoteIsland`), written, edited, unpinned and deleted on the island itself.
///
/// While both have something to show, a blue button in the island's corner switches between them, and the one picked
/// last stays. Nothing shows while the Mac is locked or nothing can be seen (`LockStateMonitor.isScreenVisible`), and
/// the now-playing adapter only runs for it while Now Playing is on and something could be seen.
@Observable
final class IslandHost {
    var isEnabled = UserDefaults.standard.bool(forKey: IslandHost.enabledKey) {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            log.notice("Island \(self.isEnabled ? "on" : "off", privacy: .public)")
            refresh()
        }
    }

    /// The bass chart follows the sound rather than bouncing on its own. Turned on in Settings, which asks macOS.
    var showsBassChart = UserDefaults.standard.bool(forKey: IslandHost.bassChartKey) {
        didSet {
            guard showsBassChart != oldValue else { return }
            UserDefaults.standard.set(showsBassChart, forKey: Self.bassChartKey)
            panel?.setContent(content())
        }
    }

    /// The line being sung, beside the title, with the island wider for it, while music plays. Off until turned on in
    /// Settings or with the island's lyrics button: each song's title, artist, album and length are sent to LRCLIB to
    /// find its lyrics.
    var showsLyrics = UserDefaults.standard.bool(forKey: IslandHost.lyricsKey) {
        didSet {
            guard showsLyrics != oldValue else { return }
            UserDefaults.standard.set(showsLyrics, forKey: Self.lyricsKey)
            panel?.setContent(content())
            placePanel(animated: true)
        }
    }

    /// How the island looks, as a theme of its own: solid black, like an iPhone's, until another is picked.
    var theme = IslandHost.savedTheme() {
        didSet {
            guard theme != oldValue else { return }
            if let data = try? JSONEncoder().encode(theme) { UserDefaults.standard.set(data, forKey: Self.themeKey) }
            panel?.setContent(content())
            panel?.hasShadow = NowPlayingIsland.castsShadow(theme)
        }
    }

    /// Where the island was dragged to, or `nil` for its own place under the menu bar of the main display.
    var position = IslandHost.savedPosition() {
        didSet {
            guard position != oldValue else { return }
            if let position, let data = try? JSONEncoder().encode(position) {
                UserDefaults.standard.set(data, forKey: Self.positionKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.positionKey)
            }
            panel?.setContent(content())
            placePanel(animated: true)
        }
    }

    /// The note pinned from the menu, kept while it's unpinned so it can be pinned again; `nil` once deleted.
    private(set) var note = IslandHost.savedNote() {
        didSet {
            guard note != oldValue else { return }
            if let note, let data = try? JSONEncoder().encode(note) {
                UserDefaults.standard.set(data, forKey: Self.noteKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.noteKey)
            }
        }
    }

    /// While a note is being written on the island, in a text field that has the keyboard.
    private(set) var isWritingNote = false

    /// The island on screen now, if any.
    private(set) var shown: IslandKind?

    /// Whether the island is on screen now.
    var isShown: Bool { shown != nil }

    /// Whether the island's corner offers the other one: both have something to show, and no note is being written.
    private(set) var canSwitch = false

    @ObservationIgnored private let lockState: LockStateMonitor
    @ObservationIgnored private let nowPlaying: NowPlayingState
    @ObservationIgnored private let widgets: WidgetServices
    @ObservationIgnored private var panel: IslandPanel?
    /// Following what's playing: Now Playing is on, and the island could be seen.
    @ObservationIgnored private var isActive = false
    /// Whether Now Playing has something to show, as last worked out: it stays so through a gap between songs.
    @ObservationIgnored private var showsNowPlaying = false
    /// Which island shows while both have something to: the one picked last. A note first, since it was pinned to be
    /// seen.
    @ObservationIgnored private var picked = IslandKind.note
    /// What's typed in the note's text field so far.
    @ObservationIgnored private var noteDraft = ""
    @ObservationIgnored private var frontmostApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    /// Whether what's playing is music, the only thing the island offers lyrics for. It stays as it was while there's
    /// briefly nothing between songs, so the island doesn't narrow and widen again.
    @ObservationIgnored private var playsMusic = true
    @ObservationIgnored private var emptyCheck: Task<Void, Never>?
    /// The window's centre when the island began to be dragged.
    @ObservationIgnored private var dragStart: CGPoint?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private static let enabledKey = "Island.enabled"
    private static let bassChartKey = "Island.bassChart"
    private static let lyricsKey = "Island.lyrics"
    private static let themeKey = "Island.theme"
    private static let positionKey = "Island.position"
    private static let noteKey = "Island.note"

    /// A theme saved by a newer Sapphire loads with what this one knows (see `Theme.init(from:)`).
    private static func savedTheme() -> Theme {
        UserDefaults.standard.data(forKey: themeKey).flatMap { try? JSONDecoder().decode(Theme.self, from: $0) }
            ?? NowPlayingIsland.standardTheme
    }

    private static func savedPosition() -> IslandPosition? {
        UserDefaults.standard.data(forKey: positionKey).flatMap { try? JSONDecoder().decode(IslandPosition.self, from: $0) }
    }

    private static func savedNote() -> PinnedNote? {
        UserDefaults.standard.data(forKey: noteKey).flatMap { try? JSONDecoder().decode(PinnedNote.self, from: $0) }
            .flatMap { PinnedNote.text(from: $0.text) != nil ? $0 : nil }
    }

    /// Over every window, but under the menus that open from the menu bar, which may reach down over it.
    private static let windowLevel = NSWindow.Level.statusBar
    /// How far above its place the island comes from as it appears, and goes as it hides: from the menu bar's side,
    /// staying within the gap under it.
    private static let entranceOffset: CGFloat = 6
    /// The curve of iOS's sheets: an ease-out that starts gently, since the island comes on its own rather than
    /// from a click, and then settles softly.
    private static let easeOut = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "IslandHost")

    init(lockState: LockStateMonitor, nowPlaying: NowPlayingState, widgets: WidgetServices) {
        self.lockState = lockState
        self.nowPlaying = nowPlaying
        self.widgets = widgets
        lockState.addHandler { [weak self] in self?.refresh() }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                           object: nil, queue: .main) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                self?.frontmostApp = app?.bundleIdentifier
                self?.update()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.placePanel() }
        })
        // Clicking anywhere off the island while a note is written on it keeps what was written.
        observers.append(NotificationCenter.default.addObserver(forName: IslandPanel.didResignKeyNotification,
                                                                object: nil, queue: .main) { [weak self] notification in
            let window = (notification.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel, window == ObjectIdentifier(panel) else { return }
                self.saveNote()
            }
        })
        refresh()
    }

    /// Whether an island could be seen at all: not while the Mac is locked, or while nothing can be seen.
    private var canShowIslands: Bool {
        !lockState.isLocked && lockState.isScreenVisible
    }

    /// Starts or stops following what's playing, as Now Playing is turned on and the screen locks or wakes, and shows
    /// or hides the island.
    private func refresh() {
        let active = isEnabled && canShowIslands
        if active != isActive {
            isActive = active
            if active {
                nowPlaying.beginUse()
                follow()
            } else {
                nowPlaying.endUse()
                emptyCheck?.cancel()
            }
        }
        // Never on the lock screen: what was typed is kept, and the island goes.
        if isWritingNote, !canShowIslands { saveNote() }
        update()
    }

    /// Calls `update()` whenever what's playing changes, for as long as the island is active.
    private func follow() {
        withObservationTracking {
            _ = nowPlaying.snapshot
            _ = nowPlaying.problem
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isActive else { return }
                self.update()
                self.follow()
            }
        }
    }

    /// Shows the island that has something to show, switches to the other, or hides it.
    private func update() {
        if let snapshot = nowPlaying.snapshot, snapshot.isMusic != playsMusic {
            playsMusic = snapshot.isMusic
            panel?.setContent(content())
            if showsLyrics, shown == .nowPlaying { placePanel(animated: true) }
        }
        showsNowPlaying = isActive && nowPlaying.isAvailable && hasSomethingLoaded && !isPlayingAppInFront
        let showsNote = canShowIslands && (isWritingNote || note?.isPinned == true)
        let kind = isWritingNote && showsNote ? .note : IslandKind.shown(nowPlaying: showsNowPlaying, note: showsNote, picked: picked)
        let switches = showsNowPlaying && showsNote && !isWritingNote
        guard kind != shown || switches != canSwitch else { return }
        let wasShown = shown
        shown = kind
        canSwitch = switches
        if kind == nil {
            hide()
        } else if wasShown == nil {
            show()
        } else {
            redraw()
            // They can be of different widths: Now Playing is wider with lyrics.
            if kind != wasShown { placePanel(animated: true) }
        }
    }

    /// Shows what changed on the island on screen, and lets it have the keyboard only while a note is written on it.
    private func redraw() {
        guard let panel else { return }
        panel.setContent(content())
        if isWritingNote, shown == .note {
            panel.takeKeyboard()
        } else {
            panel.giveUpKeyboard()
        }
    }

    /// A gap between songs doesn't count as nothing loaded until it has lasted `NowPlayingWidget.emptyDelay`.
    private var hasSomethingLoaded: Bool {
        guard let emptySince = nowPlaying.emptySince else { return true }
        let hideAt = emptySince.addingTimeInterval(NowPlayingWidget.emptyDelay)
        guard hideAt > .now else { return false }
        emptyCheck?.cancel()
        emptyCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(hideAt.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self?.update()
        }
        return showsNowPlaying
    }

    private var isPlayingAppInFront: Bool {
        guard let playing = nowPlaying.snapshot?.sourceBundleID else { return false }
        return playing == frontmostApp
    }

    /// The whole window fades in, its shadow too, and drops into place. Moving the window rather than scaling what's
    /// in it keeps the shadow the island's shape, and nothing is cut off at the window's edges.
    private func show() {
        hide(animated: false)
        guard let frame = islandFrame else { return }
        let moves = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let panel = IslandPanel(frame: moves ? frame.offsetBy(dx: 0, dy: Self.entranceOffset) : frame, content: EmptyView())
        panel.onCancel = { [weak self] in self?.cancelNote() }
        panel.alphaValue = 0
        panel.level = Self.windowLevel
        // Follows the rounded corners, and sets the island off from a dark window under it.
        panel.hasShadow = NowPlayingIsland.castsShadow(theme)
        // On every Space and over full-screen apps, left in place by Mission Control.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.panel = panel
        panel.orderFrontRegardless()
        redraw()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.4
            context.timingFunction = Self.easeOut
            panel.animator().alphaValue = 1
            if moves { panel.animator().setFrame(frame, display: true) }
        } completionHandler: {
            // The shadow takes the shape of what the window showed when it was worked out, maybe before SwiftUI drew.
            MainActor.assumeIsolated { panel.invalidateShadow() }
        }
        log.notice("Island shown (\(self.shown == .note ? "pinned note" : self.nowPlaying.snapshot?.sourceBundleID ?? "unknown app", privacy: .public))")
    }

    private func hide(animated: Bool = true) {
        guard let panel else { return }
        self.panel = nil
        dragStart = nil
        panel.giveUpKeyboard()
        guard animated else {
            panel.close()
            return
        }
        // Leaving the way it came.
        let moves = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = Self.easeOut
            panel.animator().alphaValue = 0
            if moves { panel.animator().setFrame(panel.frame.offsetBy(dx: 0, dy: Self.entranceOffset), display: true) }
        } completionHandler: {
            MainActor.assumeIsolated { panel.close() }
        }
        log.notice("Island hidden")
    }

    /// Animated, it widens or narrows from its middle, so it stays centred all the way, unless that would take it off
    /// the display. Left alone while it's dragged.
    private func placePanel(animated: Bool = false) {
        guard let panel, dragStart == nil, let frame = islandFrame else { return }
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(frame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(frame, display: true)
        }
    }

    private var isShowingLyrics: Bool { showsLyrics && playsMusic }

    /// The island on screen, in a card both islands share, so switching fades one's content into the other's on a
    /// background that stays put.
    private func content() -> some View {
        let kind = shown ?? .nowPlaying
        let nowPlayingIsland = NowPlayingIsland(theme: theme, showsBassChart: showsBassChart, showsLyrics: showsLyrics,
                                                offersLyrics: playsMusic) { [weak self] in
            self?.openPlayingApp()
        } onLyrics: { [weak self] in
            self?.showsLyrics.toggle()
        }
        let draft = Binding { [weak self] in self?.noteDraft ?? "" } set: { [weak self] in self?.noteDraft = $0 }
        let noteIsland = NoteIsland(theme: theme, text: note?.text ?? "", isEditing: isWritingNote, draft: draft) { [weak self] in
            self?.editNote()
        } onUnpin: { [weak self] in
            self?.unpinNote()
        } onDelete: { [weak self] in
            self?.deleteNote()
        } onSave: { [weak self] in
            self?.saveNote()
        } onCancel: { [weak self] in
            self?.cancelNote()
        }
        return IslandCard(theme: theme, isMoved: position != nil, isDraggable: !(kind == .note && isWritingNote),
                          onOpen: kind == .nowPlaying ? { [weak self] in self?.openPlayingApp() } : nil,
                          onDrag: { [weak self] drag in self?.drag(drag) }, onPutBack: { [weak self] in self?.putBack() },
                          switchLabel: kind == .nowPlaying ? NowPlayingIsland.switchLabel : NoteIsland.switchLabel,
                          onSwitch: canSwitch ? { [weak self] in self?.switchIsland() } : nil) { background in
            ZStack {
                switch kind {
                case .nowPlaying: nowPlayingIsland.content(on: background).transition(.opacity)
                case .note: noteIsland.content.transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: kind)
        }
        .widgetServices(widgets)
    }

    /// The size of the island on screen.
    private var islandSize: CGSize {
        shown == .note ? NoteIsland.size : NowPlayingIsland.size(showsLyrics: isShowingLyrics)
    }

    /// The island's window in its own place on `screen`: centred a little under the menu bar, or under the top of the
    /// screen while the menu bar hides itself.
    static func frame(on screen: NSScreen, showsLyrics: Bool) -> CGRect {
        IslandPlacement(screen).home(size: NowPlayingIsland.size(showsLyrics: showsLyrics))
    }

    /// Where the island's window goes now: where it was left, or in its own place.
    private var islandFrame: CGRect? {
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.displayID != nil && $0.displayID == position?.display }) ?? screens.first
        else { return nil }
        return IslandPlacement(screen).frame(size: islandSize, at: position)
    }

    /// Moves the window with the pointer, onto the display under it, and keeps where it's let go. Back in its own
    /// place, it follows the menu bar again.
    func drag(_ drag: IslandDrag) {
        guard let panel else { return }
        switch drag {
        case .moved(let distance):
            let start = dragStart ?? CGPoint(x: panel.frame.midX, y: panel.frame.midY)
            dragStart = start
            let mouse = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? panel.screen else { return }
            let size = islandSize
            let moved = CGRect(x: start.x + distance.width - size.width / 2, y: start.y + distance.height - size.height / 2,
                               width: size.width, height: size.height)
            panel.setFrame(IslandPlacement(screen).dragged(moved, snapping: !NSEvent.modifierFlags.contains(.command)), display: true)
        case .ended:
            guard dragStart != nil else { return }
            dragStart = nil
            guard let screen = panel.screen ?? NSScreen.screens.first else { return }
            let placement = IslandPlacement(screen)
            let isHome = screen == NSScreen.screens.first && placement.isHome(panel.frame)
            position = isHome ? nil : placement.position(of: panel.frame, on: screen.displayID)
            log.notice("Island moved \(isHome ? "back to its place" : "elsewhere", privacy: .public)")
        }
    }

    /// Back to its own place under the menu bar of the main display, gliding there.
    func putBack() {
        guard position != nil else { return }
        position = nil
        log.notice("Island put back")
    }

    /// Shows the other island, which stays while both have something to show.
    func switchIsland() {
        guard canSwitch, let shown else { return }
        picked = shown.other
        log.notice("Island switched to \(self.picked.rawValue, privacy: .public)")
        update()
    }

    // MARK: Pinned note

    /// Shows the note's island with an empty text field, from the menu. What's written replaces a note that was
    /// unpinned.
    func writeNote() {
        startWriting("")
    }

    /// The pinned note, in its text field on the island.
    func editNote() {
        guard let note else { return }
        startWriting(note.text)
    }

    private func startWriting(_ text: String) {
        guard canShowIslands else { return }
        noteDraft = text
        isWritingNote = true
        picked = .note
        log.notice("Writing a note on the island")
        update()
        redraw()
    }

    /// Keeps what was written, pinned. With nothing written, the note stays as it was, and a new one isn't made.
    func saveNote() {
        guard isWritingNote else { return }
        isWritingNote = false
        if let text = PinnedNote.text(from: noteDraft) {
            note = PinnedNote(text: text)
            log.notice("Note pinned")
        }
        noteDraft = ""
        update()
        redraw()
    }

    /// Leaves the note as it was, or without one if it was new.
    func cancelNote() {
        guard isWritingNote else { return }
        isWritingNote = false
        noteDraft = ""
        update()
        redraw()
    }

    /// Takes the note off the screen, keeping it for the menu to pin again.
    func unpinNote() {
        guard note?.isPinned == true else { return }
        note?.isPinned = false
        log.notice("Note unpinned")
        update()
    }

    func pinNoteAgain() {
        guard note != nil else { return }
        note?.isPinned = true
        picked = .note
        log.notice("Note pinned again")
        update()
        redraw()
    }

    func deleteNote() {
        guard note != nil else { return }
        if isWritingNote { cancelNote() }
        note = nil
        log.notice("Note deleted")
        update()
    }

    #if DEBUG
    /// The island's window, for debug builds' tests to type into and take pictures of.
    var panelForTesting: IslandPanel? { panel }
    #endif

    /// Brings the playing app to the front, as clicking it in the Dock would, which also opens a window if it has
    /// none. For a browser, that's the browser: which tab plays isn't known.
    func openPlayingApp() {
        guard let id = nowPlaying.snapshot?.sourceBundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        else {
            log.notice("Island clicked, but the playing app isn't known")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [log] _, error in
            if let error { log.error("Couldn't open \(id, privacy: .public): \(error.localizedDescription, privacy: .public)") }
        }
    }
}

private extension IslandPlacement {
    init(_ screen: NSScreen) {
        self.init(screen: screen.frame, visible: screen.visibleFrame)
    }
}
