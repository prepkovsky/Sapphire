import AppKit
import NowPlayingKit
import OSLog
import SapphireCore
import SapphireWidgets

/// Everything Sapphire runs, created once at launch.
final class AppServices {
    let lockState = LockStateMonitor()
    let layouts = LayoutModel()
    let nowPlaying: NowPlayingState
    let nowPlayingCheck: NowPlayingCheck
    let widgets: WidgetServices
    let lockScreen: LockScreenHost
    let desktop: DesktopHost
    let island: IslandHost
    let editor: LayoutEditorWindow
    let themes = ThemeLibrary()
    let sharing: Sharing
    let launchAtLogin = LaunchAtLogin()

    private let adapter: MediaRemoteAdapterSource?
    private let costLog: CostLog
    private var terminationObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "App")

    init() {
        // Left behind if an earlier run was killed or crashed: stop them before starting our own.
        let orphans = MediaRemoteAdapterSource.terminateOrphans(ofAppNamed: Bundle.main.bundleURL.lastPathComponent)
        adapter = MediaRemoteAdapterSource()
        // Only used for widgets that have lyrics turned on.
        let lyrics = LRCLibLyricsSource(userAgent: "Sapphire \(Bundle.main.appVersion) (https://github.com/prepkovsky/Sapphire)")
        nowPlaying = NowPlayingState(source: adapter, lyricsSource: lyrics)
        widgets = WidgetServices(nowPlaying: nowPlaying)
        nowPlayingCheck = NowPlayingCheck(nowPlaying: nowPlaying, layouts: layouts, lockState: lockState)
        // Before the hosts, which it measures.
        costLog = CostLog(lockState: lockState) { [weak adapter] in adapter?.processIdentifiers ?? [] }
        lockScreen = LockScreenHost(lockState: lockState, layouts: layouts, widgets: widgets)
        desktop = DesktopHost(lockState: lockState, layouts: layouts, widgets: widgets)
        island = IslandHost(lockState: lockState, nowPlaying: nowPlaying, widgets: widgets)
        costLog.shownWidgets = { [weak lockScreen, weak desktop] in (lockScreen?.shownCount ?? 0, desktop?.shownCount ?? 0) }
        costLog.islandShown = { [weak island] in island?.isShown ?? false }
        sharing = Sharing(layouts: layouts, themes: themes, lockState: lockState)
        let editor = LayoutEditorWindow(layouts: layouts, widgets: widgets, lockScreen: lockScreen, desktop: desktop, themes: themes,
                                        sharing: sharing)
        self.editor = editor
        sharing.showEditor = { [weak editor] in editor?.show() }
        removeUnusedPhotos()
        if orphans > 0 { log.notice("Stopped \(orphans, privacy: .public) adapters left over from an earlier run") }
        if adapter == nil { log.error("MediaRemoteAdapter.framework is missing from the app bundle") }
        terminationObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.shutDown() }
        }
    }

    /// Photo widgets keep copies of their photos; those of widgets that are gone can go. Not when the layout is
    /// one a newer version wrote, which may hold widgets this one can't see.
    private func removeUnusedPhotos() {
        guard !layouts.isReadOnly else { return }
        let albums = layouts.photoAlbumsInUse()
        Task.detached(priority: .background) { PhotoAlbum.removeAlbums(except: albums) }
    }

    /// The adapter would otherwise keep running after Sapphire quits.
    private func shutDown() {
        nowPlaying.shutDown()
        adapter?.terminateRunningProcesses()
    }
}
