import Observation
import SapphireCore

/// The themes to pick from: the ones Sapphire comes with, then the ones saved in `themes/`, shared by the lock screen
/// and the desktop.
@Observable
final class ThemeLibrary {
    private(set) var saved: [NamedTheme]

    @ObservationIgnored private let store: ThemeStore

    init(store: ThemeStore = .standard) {
        self.store = store
        saved = store.load()
    }

    var all: [NamedTheme] { NamedTheme.builtIn + saved }

    /// The theme `theme` is, as it comes, in whatever font: a saved one before a built-in one of the same look.
    func matching(_ theme: Theme) -> NamedTheme? {
        all.last { $0.theme.withFont(theme.font) == theme }
    }

    /// Picks up themes added or removed in the Finder.
    func reload() {
        saved = store.load()
    }

    func save(_ theme: Theme, named name: String) throws {
        try store.save(theme, named: name)
        reload()
    }

    /// Adds a theme someone passed on, under a name of its own (see `ThemeStore.install(_:)`).
    func install(_ theme: NamedTheme) throws -> NamedTheme {
        let installed = try store.install(theme)
        reload()
        return installed
    }

    /// Moves the theme's file to the Trash.
    func delete(_ theme: NamedTheme) throws {
        try store.delete(theme)
        reload()
    }
}
