import SwiftUI

@main
struct SapphireApp: App {
    @State private var lockState: LockStateMonitor
    #if DEBUG
    @State private var lockScreenTest: LockScreenTest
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
            MenuBarContent(lockScreenTest: lockScreenTest)
            #else
            MenuBarContent()
            #endif
        }

        Settings {
            SettingsView()
        }
    }
}
