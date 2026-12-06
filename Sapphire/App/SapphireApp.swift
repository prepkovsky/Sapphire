import NowPlayingKit
import SapphireWidgets
import SwiftUI

@main
struct SapphireApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var services: AppServices
    #if DEBUG
    @State private var lockScreenTest: LockScreenTest
    @State private var nowPlayingTest = NowPlayingTest()
    @State private var desktopTest = DesktopTest()
    @State private var editorSnapshot: EditorSnapshot
    @State private var islandSnapshot: IslandSnapshot
    #endif

    init() {
        // This runs before the app's run loop, where nothing autoreleased is ever released. Without a pool of its
        // own, the widget windows shown at launch would outlive being closed.
        let services = autoreleasepool { AppServices() }
        _services = State(initialValue: services)
        AppDelegate.openFiles = { [weak sharing = services.sharing] urls in sharing?.open(urls) }
        #if DEBUG
        _lockScreenTest = State(initialValue: LockScreenTest(lockState: services.lockState))
        _editorSnapshot = State(initialValue: EditorSnapshot(editor: services.editor, layouts: services.layouts))
        _islandSnapshot = State(initialValue: IslandSnapshot(widgets: services.widgets, island: services.island, themes: services.themes))
        #endif
    }

    var body: some Scene {
        MenuBarExtra("Sapphire", systemImage: "sparkles") {
            #if DEBUG
            MenuBarContent(lockScreen: services.lockScreen, desktop: services.desktop, island: services.island, editor: services.editor,
                           launchAtLogin: services.launchAtLogin, nowPlaying: services.nowPlaying,
                           nowPlayingCheck: services.nowPlayingCheck,
                           lockScreenTest: lockScreenTest, nowPlayingTest: nowPlayingTest, desktopTest: desktopTest)
            #else
            MenuBarContent(lockScreen: services.lockScreen, desktop: services.desktop, island: services.island, editor: services.editor,
                           launchAtLogin: services.launchAtLogin, nowPlaying: services.nowPlaying,
                           nowPlayingCheck: services.nowPlayingCheck)
            #endif
        }

        Settings {
            SettingsView()
                .environment(services.layouts)
                .environment(services.lockScreen)
                .environment(services.desktop)
                .environment(services.island)
                .environment(services.themes)
                .environment(services.editor)
                .environment(services.launchAtLogin)
                .widgetServices(services.widgets)
        }
    }
}
