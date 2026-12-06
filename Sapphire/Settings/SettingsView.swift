import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            WidgetsSettingsView()
                .tabItem { Label("Widgets", systemImage: "square.grid.2x2") }
            IslandSettingsView()
                .tabItem { Label("Island", systemImage: "rectangle.topthird.inset.filled") }
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
    }
}

struct GeneralSettingsView: View {
    @Environment(LaunchAtLogin.self) private var launchAtLogin

    var body: some View {
        @Bindable var launchAtLogin = launchAtLogin
        Form {
            Section {
                Toggle("Open Sapphire at login", isOn: $launchAtLogin.isEnabled)
            } footer: {
                if launchAtLogin.needsApproval {
                    HStack {
                        Text("macOS opens Sapphire at login once you allow it in Login Items.")
                        Spacer()
                        Button("Open Login Items…") { launchAtLogin.openLoginItemsSettings() }
                    }
                } else if let problem = launchAtLogin.problem {
                    Text(problem)
                } else {
                    Text("Your widgets come back after a restart without opening Sapphire yourself.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize()
    }
}

struct AboutSettingsView: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: Bundle.main.appVersion)
                Link("Source code on GitHub", destination: URL(string: "https://github.com/prepkovsky/Sapphire")!)
            } footer: {
                Text("Sapphire is free and open source under the GPL-3.0 license.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize()
    }
}
