import Foundation
import Observation
import OSLog
import SapphireCore

/// The widget layouts, loaded from `layouts.json` at launch and saved after every change.
@Observable
final class LayoutModel {
    private(set) var document: LayoutDocument
    /// Set when `layouts.json` came from a newer Sapphire. Changes then stay in memory, so going back a version
    /// never wipes the newer layout.
    private(set) var isReadOnly = false

    @ObservationIgnored private let store: LayoutStore
    private static let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "Layouts")

    init(store: LayoutStore = .standard) {
        self.store = store
        switch store.load() {
        case .loaded(let document):
            self.document = document
        case .missing:
            document = DefaultLayouts.document
        case .newerVersion(let version):
            document = DefaultLayouts.document
            isReadOnly = true
            Self.log.error("layouts.json is from a newer Sapphire (schema \(version, privacy: .public)); using defaults and leaving it alone")
        case .unreadable(let reason):
            document = DefaultLayouts.document
            Self.log.error("layouts.json is unreadable (\(reason, privacy: .public)); using defaults")
            do {
                let moved = try store.moveAside()
                Self.log.notice("Moved the unreadable file to \(moved.lastPathComponent, privacy: .public)")
            } catch {
                Self.log.error("Couldn't move the unreadable file aside: \(String(describing: error), privacy: .public)")
                isReadOnly = true
            }
        }
    }

    func update(_ surface: Surface, _ change: (inout GridLayout) -> Void) {
        change(&document[surface])
        save()
    }

    private func save() {
        guard !isReadOnly else { return }
        do {
            try store.save(document)
        } catch {
            Self.log.error("Couldn't save layouts.json: \(String(describing: error), privacy: .public)")
        }
    }
}
