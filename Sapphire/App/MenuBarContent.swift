import SwiftUI

struct MenuBarContent: View {
    @Bindable var lockScreen: LockScreenHost
    @Bindable var desktop: DesktopHost
    let editor: LayoutEditorWindow
    #if DEBUG
    let lockScreenTest: LockScreenTest
    let nowPlayingTest: NowPlayingTest
    let desktopTest: DesktopTest
    #endif
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text("Sapphire \(Bundle.main.appVersion)")

        Divider()

        Toggle("Widgets on Lock Screen", isOn: $lockScreen.isEnabled)
        if let problem = lockScreen.problem {
            Text(problem)
        }
        Toggle("Widgets on Desktop", isOn: $desktop.isEnabled)
        Button("Edit Widgets…") {
            editor.show()
        }
        Toggle("Arrange on Lock Screen", isOn: $lockScreen.isArranging)
            .disabled(!lockScreen.isEnabled)

        Divider()

        Button("Settings…") {
            openSettings()
            // A menu bar app isn't active by default, so the window would open behind other apps.
            NSApp.activate()
        }
        .keyboardShortcut(",")

        #if DEBUG
        DeveloperMenu(lockScreenTest: lockScreenTest, nowPlayingTest: nowPlayingTest, desktopTest: desktopTest)
        #endif

        Divider()

        Button("Quit Sapphire") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
