import NowPlayingKit
import SwiftUI

/// The Now Playing island's switch, and its bass chart's, which is where macOS is asked to let Sapphire hear what
/// the Mac plays.
struct IslandSettingsView: View {
    @Environment(IslandHost.self) private var island
    @Environment(BassMeter.self) private var meter
    @Environment(NowPlayingState.self) private var nowPlaying

    var body: some View {
        @Bindable var island = island
        Form {
            Section {
                Toggle("Show what's playing at the top of the screen", isOn: $island.isEnabled)
            } footer: {
                Text("While a song or video is playing or paused, an island floats just under the menu bar of your main display, over every window. Its buttons play, pause and skip; click anywhere else on it to open the app that's playing. It steps aside while that app is in front.")
            }
            Section {
                Toggle("Show lyrics", isOn: $island.showsLyrics)
            } footer: {
                Text("The line being sung appears beside the song's title, and the island gets a little wider to fit it. To find the lyrics, each song's title, artist, album and length are sent to LRCLIB.")
            }
            Section {
                Toggle("Bass chart follows the music", isOn: bassChart)
                    .disabled(!BassMeter.isSupported)
            } footer: {
                bassChartFooter
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize()
    }

    private var bassChart: Binding<Bool> {
        Binding {
            island.showsBassChart && BassMeter.isSupported
        } set: { shows in
            island.showsBassChart = shows
            // Asked here, never by the island, so the prompt only ever follows this switch.
            if shows, !meter.hasAsked { meter.requestAccess() }
        }
    }

    @ViewBuilder
    private var bassChartFooter: some View {
        if !BassMeter.isSupported {
            Text("Needs macOS 14.2 or later. Until then, the chart's bars bounce on their own.")
        } else if island.showsBassChart, meter.hearsSound == false, nowPlaying.snapshot?.isPlaying == true {
            HStack {
                Text("Sapphire hears only silence while music plays. Allow it under System Audio Recording Only, in Screen & System Audio Recording.")
                Spacer()
                Button("Open Privacy & Security…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                }
            }
        } else {
            Text("The bars follow the low end of whatever your Mac plays. macOS asks once to let Sapphire hear it; nothing is recorded or kept. Turned off, they bounce on their own.")
        }
    }
}
