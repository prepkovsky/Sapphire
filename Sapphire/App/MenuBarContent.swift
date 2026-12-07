import NowPlayingKit
import SapphireWidgets
import SwiftUI

struct MenuBarContent: View {
    @Bindable var lockScreen: LockScreenHost
    @Bindable var desktop: DesktopHost
    @Bindable var island: IslandHost
    let editor: LayoutEditorWindow
    @Bindable var launchAtLogin: LaunchAtLogin
    let nowPlaying: NowPlayingState
    let nowPlayingCheck: NowPlayingCheck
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
        Toggle("Now Playing Island", isOn: $island.isEnabled)
        noteItems
        Button("Edit Widgets…") {
            editor.show()
        }
        Toggle("Arrange on Lock Screen", isOn: $lockScreen.isArranging)
            .disabled(!lockScreen.isEnabled)
        if let problem = nowPlaying.problem {
            Text(Self.describe(problem))
            if problem != .missing {
                Button("Check Now Playing Again") {
                    nowPlayingCheck.checkNow()
                }
            }
        }

        Divider()

        Toggle("Open at Login", isOn: $launchAtLogin.isEnabled)
        if launchAtLogin.needsApproval {
            Button("Allow in Login Items…") {
                launchAtLogin.openLoginItemsSettings()
            }
        }
        if let problem = launchAtLogin.problem {
            Text(problem)
        }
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

    /// A note pinned to the island, written on the island itself. Run once the menu has closed, so the island can
    /// take the keyboard.
    @ViewBuilder
    private var noteItems: some View {
        if let note = island.note {
            if note.isPinned {
                Button("Edit Pinned Note…") { Task { island.editNote() } }
            } else {
                Button("Pin Note Again") { Task { island.pinNoteAgain() } }
                Button("Pin a New Note…") { Task { island.writeNote() } }
            }
        } else {
            Button("Pin a Note…") { Task { island.writeNote() } }
        }
    }

    private static func describe(_ problem: NowPlayingState.Problem) -> String {
        switch problem {
        case .missing: "Now Playing isn't available: its helper is missing from Sapphire"
        case .keepsStopping: "Now Playing isn't working: its helper keeps stopping"
        case .blocked: "Now Playing isn't working: macOS isn't letting Sapphire see what's playing"
        }
    }
}
