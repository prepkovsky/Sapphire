import SwiftUI

struct MenuBarContent: View {
    #if DEBUG
    let lockScreenTest: LockScreenTest
    let nowPlayingTest: NowPlayingTest
    #endif
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text("Sapphire \(Bundle.main.appVersion)")

        Divider()

        Button("Settings…") {
            openSettings()
            // A menu bar app isn't active by default, so the window would open behind other apps.
            NSApp.activate()
        }
        .keyboardShortcut(",")

        #if DEBUG
        DeveloperMenu(lockScreenTest: lockScreenTest, nowPlayingTest: nowPlayingTest)
        #endif

        Divider()

        Button("Quit Sapphire") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
