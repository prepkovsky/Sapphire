import Foundation
import Observation
import OSLog
import SapphireCore
import SwiftUI

public struct ShortcutItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// The shortcut's name in the Shortcuts app, which is how it's run.
    public var name: String
    public var symbol: String
    public var color: WidgetColor

    public init(id: UUID = UUID(), name: String, symbol: String = "bolt.fill", color: WidgetColor = .blue) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.color = color
    }
}

/// Runs shortcuts with the `shortcuts` command macOS comes with, and remembers how each run went for a moment.
@MainActor
@Observable
public final class ShortcutsRunner {
    public enum RunState: Sendable { case running, succeeded, failed }

    public private(set) var states: [String: RunState] = [:]
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "Shortcuts")

    public init() {}

    public func run(_ name: String) {
        guard states[name] != .running else { return }
        states[name] = .running
        Task {
            let status = await Self.execute(["run", name])
            if status != 0 { log.error("Shortcut ended with status \(status, privacy: .public)") }
            states[name] = status == 0 ? .succeeded : .failed
            try? await Task.sleep(for: .seconds(2))
            if states[name] != .running { states[name] = nil }
        }
    }

    /// The names of the user's shortcuts, for the editor.
    public static func installed() async -> [String] {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return [String]() }
            // Read before waiting, so a long list can't fill the pipe and stall the command.
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: output, as: UTF8.self)
                .split(whereSeparator: \.isNewline)
                .map(String.init)
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }.value
    }

    /// Waits for the command without holding a thread, since a shortcut can take as long as it likes.
    private nonisolated static func execute(_ arguments: [String]) async -> Int32 {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: -1)
            }
        }
    }
}

public struct ShortcutsWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var items: [ShortcutItem]

        public init(items: [ShortcutItem] = []) {
            self.items = items
        }

        private enum CodingKeys: String, CodingKey { case items }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            items = container.value(.items, default: [])
        }
    }

    public static let kind = "shortcuts"
    public static let displayName = "Shortcuts"
    public static let symbol = "square.2.layers.3d.top.filled"
    public static let color = Color.purple
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.personal

    /// The shortcuts are the person's, and named as they named them.
    public static func shared(_ options: Options) -> Options {
        var options = options
        options.items = []
        return options
    }
    /// Running a shortcut from the lock screen would let anyone at the Mac do what it does without the password.
    public static let surfaces: [Surface] = [.desktop]

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        [WidgetVariant("grid", "Grid"), WidgetVariant("list", "List")]
    }

    /// How many buttons fit, and in how many columns.
    static func grid(size: WidgetSize, variant: String) -> (count: Int, columns: Int) {
        switch (size, variant) {
        case (.small, "list"): (3, 1)
        case (.small, _): (4, 2)
        case (.large, "list"): (12, 2)
        case (.large, _): (16, 4)
        case (_, "list"): (6, 2)
        default: (8, 4)
        }
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        ShortcutsView(options: options, context: context)
    }
}

struct ShortcutsView: View {
    @Environment(ShortcutsRunner.self) private var runner
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: ShortcutsWidget.Options
    let context: WidgetContext

    var body: some View {
        let grid = ShortcutsWidget.grid(size: context.size, variant: context.variant)
        let items = Array(options.items.prefix(grid.count))
        if items.isEmpty {
            WidgetPlaceholder(symbol: "square.2.layers.3d", text: "Add shortcuts in the editor")
        } else {
            let rows = stride(from: 0, to: items.count, by: grid.columns).map { Array(items[$0..<min($0 + grid.columns, items.count)]) }
            let maxRows = (grid.count + grid.columns - 1) / grid.columns
            let rowHeight = (context.size.points.height - 24 - 8 * CGFloat(maxRows - 1)) / CGFloat(maxRows)
            VStack(spacing: 8) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 8) {
                        ForEach(row) { item in
                            if context.variant == "list" { listButton(item) } else { tile(item) }
                        }
                        // Keeps buttons in a short last row the same width as the rest.
                        ForEach(0..<(grid.columns - row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
                    }
                    .frame(height: rowHeight)
                }
                if rows.count < maxRows { Spacer(minLength: 0) }
            }
            .padding(12)
        }
    }

    private func color(_ item: ShortcutItem) -> Color { .accent(item.color.color, monochrome: isMonochrome) }

    private func tile(_ item: ShortcutItem) -> some View {
        Button {
            runner.run(item.name)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                status(item, symbolSize: context.size == .small ? 18 : 16)
                Spacer(minLength: 0)
                Text(item.name)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(.white)
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(color(item).gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func listButton(_ item: ShortcutItem) -> some View {
        Button {
            runner.run(item.name)
        } label: {
            HStack(spacing: 8) {
                status(item, symbolSize: 13)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(color(item).gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(item.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The shortcut's symbol, or how its run is going.
    @ViewBuilder
    private func status(_ item: ShortcutItem, symbolSize: CGFloat) -> some View {
        switch runner.states[item.name] {
        case .running:
            ProgressView().controlSize(.small).tint(.white)
        case .succeeded:
            Image(systemName: "checkmark").font(.system(size: symbolSize, weight: .bold))
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: symbolSize, weight: .bold))
        case nil:
            Image(systemName: item.symbol).font(.system(size: symbolSize, weight: .semibold))
        }
    }
}
