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
            MenuBarContent(lockScreen: services.lockScreen, lockScreenTest: lockScreenTest, nowPlayingTest: nowPlayingTest,
                           desktopTest: desktopTest)
            #else
            MenuBarContent(lockScreen: services.lockScreen)
            #endif
        }

        Settings {
            SettingsView()
        }
    }
}
