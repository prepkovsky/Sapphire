import SwiftUI

@main
struct SapphireApp: App {
    @State private var lockState: LockStateMonitor
    #if DEBUG
    @State private var lockScreenTest: LockScreenTest
    @State private var nowPlayingTest = NowPlayingTest()
    @State private var desktopTest = DesktopTest()
    #endif

    init() {
        let lockState = LockStateMonitor()
        _lockState = State(initialValue: lockState)
        #if DEBUG
        _lockScreenTest = State(initialValue: LockScreenTest(lockState: lockState))
        #endif
    }

    var body: some Scene {
        MenuBarExtra("Sapphire", systemImage: "sparkles") {
            #if DEBUG
            MenuBarContent(lockScreenTest: lockScreenTest, nowPlayingTest: nowPlayingTest, desktopTest: desktopTest)
            #else
            MenuBarContent()
            #endif
        }

        Settings {
            SettingsView()
        }
    }
}
