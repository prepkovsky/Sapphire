import NowPlayingKit
import SapphireWidgets
import SwiftUI

@main
struct SapphireApp: App {
    @State private var services: AppServices
    #if DEBUG
    @State private var lockScreenTest: LockScreenTest
    @State private var nowPlayingTest = NowPlayingTest()
    @State private var desktopTest = DesktopTest()
    #endif

    init() {
        let services = AppServices()
        _services = State(initialValue: services)
        #if DEBUG
        _lockScreenTest = State(initialValue: LockScreenTest(lockState: services.lockState))
        #endif
    }

    var body: some Scene {
        MenuBarExtra("Sapphire", systemImage: "sparkles") {
            #if DEBUG
            MenuBarContent(lockScreen: services.lockScreen, desktop: services.desktop, editor: services.editor,
                           lockScreenTest: lockScreenTest, nowPlayingTest: nowPlayingTest, desktopTest: desktopTest)
            #else
            MenuBarContent(lockScreen: services.lockScreen, desktop: services.desktop, editor: services.editor)
            #endif
        }

        Settings {
            SettingsView()
                .environment(services.layouts)
                .environment(services.lockScreen)
                .environment(services.desktop)
                .environment(services.editor)
                .environment(services.nowPlaying)
                .environment(services.battery)
        }
    }
}
