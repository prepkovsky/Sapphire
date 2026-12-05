import AppKit
import Observation
import OSLog
import SapphireCore
import SapphireWidgets
import UniformTypeIdentifiers

extension UTType {
    static let sapphireSetup = UTType(exportedAs: "dev.patrikrepkovsky.sapphire.setup")
    static let sapphireTheme = UTType(exportedAs: "dev.patrikrepkovsky.sapphire.theme")
}

/// Setups and themes passed on as files: exported from the editor, and taken in from the Finder or the editor's
/// Import…. A file that comes in is shown in the editor first (`ImportSheet`), and never while the screen is locked.
@Observable
final class Sharing {
    /// A file that came in, to look at before using it.
    struct Incoming: Identifiable {
        enum Content {
            /// Already made safe with `SetupSharing.received`, which left out `leftOut` widgets.
            case setup(Setup, leftOut: Int)
            case theme(NamedTheme)
        }

        let id = UUID()
        let content: Content
    }

    /// What the layouts were before a setup was used on `surfaces`, on every display.
    struct Replaced {
        let setupName: String
        let surfaces: [Surface]
        let document: LayoutDocument
    }

    /// The file being looked at in the editor's import sheet.
    var incoming: Incoming?
    /// Why the last file couldn't be opened or saved, for an alert in the editor.
    var problem: String?
    /// The layouts as they were before the last setup was used, to put back until Sapphire quits.
    private(set) var replaced: Replaced?

    /// What the editor offers to put back: the last setup used, while putting back would change something, so not
    /// once the setup has been undone (and again if it's redone).
    var putBackOffer: Replaced? {
        guard let replaced,
              replaced.surfaces.contains(where: { layouts.document.differs(from: replaced.document, on: $0) })
        else { return nil }
        return replaced
    }

    /// Brings up the editor, where files that come in are shown. Set by `AppServices`.
    @ObservationIgnored var showEditor: () -> Void = {}
    @ObservationIgnored private var queue: [Incoming] = []
    @ObservationIgnored private var openedWhileLocked: [URL] = []
    @ObservationIgnored private let layouts: LayoutModel
    @ObservationIgnored private let themes: ThemeLibrary
    @ObservationIgnored private let lockState: LockStateMonitor
    private static let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "Sharing")
    /// Far bigger than any real setup or theme. Anything bigger isn't read.
    private static let largestFile = 5_000_000

    init(layouts: LayoutModel, themes: ThemeLibrary, lockState: LockStateMonitor) {
        self.layouts = layouts
        self.themes = themes
        self.lockState = lockState
        lockState.addLockHandler { [weak self] isLocked in
            guard !isLocked, let self, !openedWhileLocked.isEmpty else { return }
            let urls = openedWhileLocked
            openedWhileLocked = []
            open(urls)
        }
    }

    // MARK: Taking files in

    /// Files opened with Sapphire, such as a setup double-clicked in the Finder. While the screen is locked they
    /// wait for it to be unlocked, so nothing is shown over the lock screen.
    func open(_ urls: [URL]) {
        guard !lockState.isLocked else {
            openedWhileLocked += urls
            return
        }
        Self.log.notice("Opening \(urls.count, privacy: .public) files")
        for url in urls { read(url) }
        showEditor()
        presentNext()
    }

    /// Shows the next file that came in, once the sheet for the last one is gone.
    func presentNext() {
        guard incoming == nil, !queue.isEmpty else { return }
        incoming = queue.removeFirst()
    }

    func importFiles() async {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.sapphireSetup, .sapphireTheme]
        panel.allowsMultipleSelection = true
        panel.message = "Choose setups or themes to look at before using them."
        guard await run(panel) else { return }
        open(panel.urls)
    }

    private func read(_ url: URL) {
        do {
            queue.append(try Self.incoming(from: url))
        } catch {
            problem = error.message
        }
    }

    /// Why a file couldn't be taken in, said for the person who opened it.
    struct ReadProblem: Error {
        let message: String
    }

    /// The setup or theme in a file, a setup already made safe (`SetupSharing.received`).
    static func incoming(from url: URL) throws(ReadProblem) -> Incoming {
        let name = url.deletingPathExtension().lastPathComponent
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= largestFile else { throw ReadProblem(message: "“\(name)” is too big to be a Sapphire setup or theme.") }
            switch url.pathExtension.lowercased() {
            case SetupFile.fileExtension:
                var setup = try SetupFile.decode(Data(contentsOf: url))
                if setup.name.isEmpty { setup.name = name }
                let received = SetupSharing.received(setup)
                return Incoming(content: .setup(received.setup, leftOut: received.leftOut))
            case ThemeStore.fileExtension:
                var theme = try ThemeStore.decode(Data(contentsOf: url))
                if theme.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { theme.name = name }
                return Incoming(content: .theme(theme))
            default:
                throw ReadProblem(message: "“\(url.lastPathComponent)” isn't a Sapphire setup or theme.")
            }
        } catch let problem as ReadProblem {
            throw problem
        } catch SetupFile.ReadError.newerVersion {
            throw ReadProblem(message: "“\(name)” was made with a newer version of Sapphire. Update Sapphire to use it.")
        } catch SetupFile.ReadError.empty {
            throw ReadProblem(message: "“\(name)” has nothing for the lock screen or the desktop.")
        } catch {
            log.error("Couldn't read an opened file: \(String(describing: error), privacy: .public)")
            throw ReadProblem(message: "“\(name)” can't be read. It may be damaged, or not a Sapphire file.")
        }
    }

    // MARK: Using what came in

    /// Puts the setup on `surfaces` in place of what's there, keeping that to put back. Displays with widgets of
    /// their own get the setup too, except those in `kept`, by surface.
    func use(_ setup: Setup, on surfaces: [Surface], keeping kept: Set<LayoutTarget> = []) {
        let before = layouts.document
        let used = surfaces.filter { setup.layouts[$0] != nil }
        layouts.asOneStep {
            for surface in used {
                guard let layout = setup.layouts[surface] else { continue }
                let keptDisplays = Set(kept.filter { $0.surface == surface }.compactMap(\.display))
                layouts.replace(surface, with: layout, keepingOwnWidgetsOf: keptDisplays)
            }
        }
        guard !used.isEmpty else { return }
        replaced = Replaced(setupName: setup.name, surfaces: used, document: before)
    }

    func putBack() {
        guard let replaced else { return }
        layouts.asOneStep {
            for surface in replaced.surfaces { layouts.restore(surface, from: replaced.document) }
        }
        self.replaced = nil
    }

    /// Keeps the setup, and stops offering to put back what was there.
    func keepSetup() {
        replaced = nil
    }

    /// Adds the theme to the user's, and puts it on `surfaces` keeping each one's font, as picking a theme does.
    func add(_ theme: NamedTheme, usingOn surfaces: [Surface]) {
        do {
            let installed = try themes.install(theme)
            layouts.asOneStep {
                for surface in surfaces {
                    layouts.updateTheme(on: surface) { $0 = installed.theme.withFont($0.font) }
                }
            }
        } catch {
            problem = "Couldn't add the theme: \(error.localizedDescription)"
        }
    }

    // MARK: Passing on

    /// Saves both surfaces as a setup, without anything personal (see `SetupSharing`).
    func exportSetup() async {
        guard let url = await chooseDestination(for: .sapphireSetup, name: "My Setup",
                                                message: "Places, notes, lists, photos, habits and shortcuts stay on this Mac.")
        else { return }
        let setup = SetupSharing.setup(named: url.deletingPathExtension().lastPathComponent, from: layouts.document)
        write(to: url) { try SetupFile.encode(setup) }
    }

    func export(_ theme: NamedTheme) async {
        guard let url = await chooseDestination(for: .sapphireTheme, name: theme.name, message: nil) else { return }
        let named = NamedTheme(name: url.deletingPathExtension().lastPathComponent, theme: theme.theme)
        write(to: url) { try ThemeStore.encode(named) }
    }

    private func chooseDestination(for type: UTType, name: String, message: String?) async -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        if let message { panel.message = message }
        return await run(panel) ? panel.url : nil
    }

    /// As a sheet on the window it was asked from: the editor.
    private func run(_ panel: NSSavePanel) async -> Bool {
        let response = if let window = NSApp.keyWindow {
            await panel.beginSheetModal(for: window)
        } else {
            await panel.begin()
        }
        return response == .OK
    }

    private func write(to url: URL, _ data: () throws -> Data) {
        do {
            try data().write(to: url, options: .atomic)
        } catch {
            problem = "Couldn't save “\(url.lastPathComponent)”: \(error.localizedDescription)"
        }
    }
}
