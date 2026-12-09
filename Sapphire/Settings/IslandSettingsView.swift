import NowPlayingKit
import SapphireCore
import SapphireWidgets
import SwiftUI

/// The Now Playing island: its switch, its look (a theme of its own, with the editor's controls), its lyrics, and its
/// bass chart, which is where macOS is asked to let Sapphire hear what the Mac plays. Every change shows at once on
/// the preview and the real island.
struct IslandSettingsView: View {
    @Environment(IslandHost.self) private var island
    @Environment(BassMeter.self) private var meter
    @Environment(NowPlayingState.self) private var nowPlaying

    private var theme: Theme { island.theme }

    var body: some View {
        @Bindable var island = island
        Form {
            Section {
                Toggle("Show what's playing at the top of the screen", isOn: $island.isEnabled)
                if island.position != nil {
                    LabeledContent("Moved from under the menu bar") {
                        Button("Put Back") { island.putBack() }
                    }
                }
            } footer: {
                Text("While a song or video is playing or paused, an island floats just under the menu bar of your main display, over every window. Its buttons play, pause and skip; click anywhere else on it to open the app that's playing, or drag it wherever you like. It steps aside while that app is in front. A note pinned from Sapphire's menu shows in the same place and look; while both have something to show, the blue button in the island's corner switches between them.")
            }
            Section {
                IslandPreview(theme: theme, showsLyrics: island.showsLyrics)
                    .padding(.vertical, 4)
                IslandThemeGallery()
            } header: {
                Text("Look")
            } footer: {
                Text("The island has a theme of its own. Saved themes come from the editor. Picking one keeps your font.")
            }
            Section {
                BackgroundEditor(background: theme.background, colorsDisabled: theme.isMonochrome) { background in
                    island.theme.background = background
                }
            } header: {
                Text("Background")
            } footer: {
                Text(theme.isMonochrome && theme.background.style != .none
                     ? "A monochrome island is neutral glass, so colours wait until monochrome is off."
                     : theme.background.style.summary + (theme.background.hasColor ? theme.background.tintSource.summary : ""))
            }
            Section("Shape") {
                CornerSlider(radius: theme.cornerRadius) { island.theme.cornerRadius = $0 }
                // Neutral glass always casts a shadow.
                let alwaysShadowed = theme.isMonochrome && theme.background.style != .none
                Toggle("Shadow", isOn: Binding { theme.hasShadow || alwaysShadowed } set: { island.theme.hasShadow = $0 })
                    .disabled(theme.background.style == .none || alwaysShadowed)
            }
            Section {
                FontPicker(selection: theme.font) { island.theme.font = $0 }
                Toggle("Monochrome", isOn: $island.theme.isMonochrome)
                if theme.isMonochrome {
                    Toggle("Keep the album cover in colour", isOn: $island.theme.keepsArtworkInColor)
                }
            } header: {
                Text("Text")
            } footer: {
                Text("Monochrome turns the island black and white, on neutral glass, though the album cover can keep its colour.")
            }
            Section {
                Toggle("Show lyrics", isOn: $island.showsLyrics)
            } footer: {
                Text("The line being sung appears beside the song's title, and the island gets much wider to fit both. The speech bubble on the island, under the bass chart, turns them on and off too. Only for music: videos, podcasts and audiobooks keep the island narrow, with no speech bubble. To find the lyrics, each song's title, artist, album and length are sent to LRCLIB.")
            }
            Section {
                Toggle("Bass chart follows the music", isOn: bassChart)
                    .disabled(!BassMeter.isSupported)
            } footer: {
                bassChartFooter
            }
        }
        .formStyle(.grouped)
        // Everything at once would be taller than the screen, so the form scrolls.
        .frame(width: 560, height: 680)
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

/// The island drawn at its real size over the wallpaper, then scaled to the width it's given. Shows what's playing,
/// or a sample song, with lyrics as the island has them for it.
private struct IslandPreview: View {
    @Environment(NowPlayingState.self) private var nowPlaying

    let theme: Theme
    let showsLyrics: Bool
    var inset: CGFloat = 14

    var body: some View {
        let offersLyrics = nowPlaying.snapshot?.isMusic ?? true
        let size = NowPlayingIsland.size(showsLyrics: showsLyrics && offersLyrics)
        let framed = CGSize(width: size.width + 2 * inset, height: size.height + 2 * inset)
        GeometryReader { proxy in
            NowPlayingIsland(theme: theme, showsBassChart: false, showsLyrics: showsLyrics, offersLyrics: offersLyrics,
                             isPreview: true)
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(NowPlayingIsland.castsShadow(theme) ? 0.3 : 0), radius: 10, y: 4)
                .padding(inset)
                .scaleEffect(proxy.size.width / framed.width, anchor: .topLeading)
        }
        .aspectRatio(framed.width / framed.height, contentMode: .fit)
        .background { WallpaperView() }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityLabel("Preview of the island")
    }
}

/// The island's own look, then every theme, each drawn as a small island to pick by clicking it.
private struct IslandThemeGallery: View {
    @Environment(IslandHost.self) private var island
    @Environment(ThemeLibrary.self) private var library

    private var themes: [NamedTheme] {
        [NamedTheme(name: "Island", theme: NowPlayingIsland.standardTheme)] + library.all
    }

    var body: some View {
        let current = island.theme
        let matching = themes.last { $0.theme.withFont(current.font) == current }
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                ForEach(themes) { named in
                    let isPicked = named.id == matching?.id
                    Button {
                        island.theme = named.theme.withFont(current.font)
                    } label: {
                        VStack(spacing: 4) {
                            IslandPreview(theme: named.theme.withFont(current.font), showsLyrics: false, inset: 22)
                                .allowsHitTesting(false)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(isPicked ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isPicked ? 2.5 : 1)
                                }
                            Text(named.name)
                                .font(.caption.weight(isPicked ? .semibold : .regular))
                                .foregroundStyle(isPicked ? .primary : .secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(named.name)
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
                }
            }
            Text(matching.map { "\($0.name), as it comes" } ?? "Your own changes")
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .onAppear { library.reload() }
    }
}
