import SwiftUI

struct SettingsView: View {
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
        .frame(width: 420)
        .fixedSize()
    }
}

#Preview {
    SettingsView()
}
