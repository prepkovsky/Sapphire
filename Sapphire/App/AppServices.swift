import AppKit
import NowPlayingKit
import OSLog
import SapphireWidgets

/// Everything Sapphire runs, created once at launch.
final class AppServices {
    let lockState = LockStateMonitor()
    let layouts = LayoutModel()
    let battery = BatteryState()
    let nowPlaying: NowPlayingState
    let lockScreen: LockScreenHost
    let desktop: DesktopHost
    let editor: LayoutEditorWindow

    private let adapter: MediaRemoteAdapterSource?
    private var terminationObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "App")

    init() {
        // Left behind if an earlier run was killed or crashed: stop them before starting our own.
        let orphans = MediaRemoteAdapterSource.terminateOrphans(ofAppNamed: Bundle.main.bundleURL.lastPathComponent)
        adapter = MediaRemoteAdapterSource()
        // Only used for widgets that have lyrics turned on.
        let lyrics = LRCLibLyricsSource(userAgent: "Sapphire \(Bundle.main.appVersion) (https://github.com/prepkovsky/Sapphire)")
        nowPlaying = NowPlayingState(source: adapter, lyricsSource: lyrics)
        lockScreen = LockScreenHost(lockState: lockState, layouts: layouts, nowPlaying: nowPlaying, battery: battery)
        desktop = DesktopHost(lockState: lockState, layouts: layouts, nowPlaying: nowPlaying, battery: battery)
        editor = LayoutEditorWindow(layouts: layouts, nowPlaying: nowPlaying, battery: battery, lockScreen: lockScreen,
                                    desktop: desktop)
        if orphans > 0 { log.notice("Stopped \(orphans, privacy: .public) adapters left over from an earlier run") }
        if adapter == nil { log.error("MediaRemoteAdapter.framework is missing from the app bundle") }
        terminationObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.shutDown() }
        }
    }

    /// The adapter would otherwise keep running after Sapphire quits.
    private func shutDown() {
        nowPlaying.shutDown()
        adapter?.terminateRunningProcesses()
    }
}
