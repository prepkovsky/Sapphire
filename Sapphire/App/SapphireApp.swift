import SwiftUI

@main
struct SapphireApp: App {
    var body: some Scene {
        MenuBarExtra("Sapphire", systemImage: "sparkles") {
            MenuBarContent()
        }

        Settings {
            SettingsView()
        }
    }
}
