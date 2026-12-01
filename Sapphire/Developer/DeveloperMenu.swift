#if DEBUG
import SwiftUI

struct DeveloperMenu: View {
    @Bindable var lockScreenTest: LockScreenTest

    var body: some View {
        Menu("Developer") {
            Toggle("Lock Screen Test", isOn: $lockScreenTest.isEnabled)
            Text(lockScreenTest.status)
            Button(lockScreenTest.panels.isEmpty ? "Show Test Panels Now" : "Hide Test Panels") {
                lockScreenTest.togglePanelsNow()
            }
            Divider()
            Button("Crash in 20 Seconds") {
                lockScreenTest.crashSoon()
            }
        }
    }
}
#endif
