import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            WidgetsSettingsView()
                .tabItem { Label("Widgets", systemImage: "square.grid.2x2") }
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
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
