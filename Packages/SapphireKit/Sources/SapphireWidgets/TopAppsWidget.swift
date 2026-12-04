import AppKit
import Darwin
import Foundation
import Observation
import SapphireCore
import SwiftUI

/// What an app uses, its helper processes included.
public struct AppUsage: Identifiable, Hashable, Sendable {
    /// The app bundle's path.
    public var id: String
    public var name: String
    /// Like Activity Monitor: 1 is one core kept busy, so a busy app can pass 1.
    public var cpu: Double
    /// Bytes, as Activity Monitor's Memory column counts them.
    public var memory: UInt64

    public init(id: String, name: String, cpu: Double, memory: UInt64) {
        self.id = id
        self.name = name
        self.cpu = cpu
        self.memory = memory
    }
}

/// Reads every process's CPU time and memory, and adds them up by the app they belong to. Runs off the main thread;
/// each sample compares CPU time with the last one.
struct ProcessSampler {
    private struct Last {
        var started: UInt64
        var app: String
        var cpuTime: UInt64
    }

    private var last: [pid_t: Last] = [:]
    private var lastSampled: UInt64?
    /// Processes that aren't in an app, or that belong to another user and can't be read: most of them, so they're
    /// skipped. Looked at again every `recheckInterval` samples, in case a process number has been reused.
    private var skipped: Set<pid_t> = []
    /// When each process known not to be in an app started, so looking again doesn't look its path up again.
    private var notInApps: [pid_t: UInt64] = [:]
    private var samplesSinceRecheck = 0
    static let recheckInterval = 20
    /// Looking names up is most of a sample's work, and they rarely change.
    private var names: [String: String] = [:]
    private let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// The outermost app bundle in a path, so helpers inside an app count as that app:
    /// "/Applications/Google Chrome.app/Contents/Frameworks/…/Google Chrome Helper.app/…" is Google Chrome.
    static func appPath(forExecutable path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    /// The apps, busiest first. `cpu` is 0 for every app the first time.
    mutating func sample() -> [AppUsage] {
        let now = mach_absolute_time()
        let elapsed = lastSampled.map { nanoseconds(now - $0) } ?? 0
        lastSampled = now

        let processes = Self.allProcesses()
        samplesSinceRecheck += 1
        if samplesSinceRecheck >= Self.recheckInterval {
            skipped.removeAll()
            let running = Set(processes)
            notInApps = notInApps.filter { running.contains($0.key) }
            samplesSinceRecheck = 0
        }
        var totals: [String: (cpu: UInt64, memory: UInt64)] = [:]
        var seen: [pid_t: Last] = [:]
        for pid in processes where !skipped.contains(pid) {
            guard let usage = Self.usage(of: pid) else {
                skipped.insert(pid)
                continue
            }
            // A pid can be reused by a new process; its start time tells them apart.
            let started = usage.ri_proc_start_abstime
            if notInApps[pid] == started {
                skipped.insert(pid)
                continue
            }
            var entry = last[pid]
            if entry?.started != started {
                let path = Self.path(of: pid)
                guard let path else {
                    // Gone already, most likely.
                    skipped.insert(pid)
                    continue
                }
                guard let app = Self.appPath(forExecutable: path) else {
                    notInApps[pid] = started
                    skipped.insert(pid)
                    continue
                }
                entry = Last(started: started, app: app, cpuTime: 0)
            }
            guard var entry else { continue }
            let cpuTime = usage.ri_user_time + usage.ri_system_time
            let busy = elapsed > 0 && cpuTime >= entry.cpuTime ? cpuTime - entry.cpuTime : 0
            totals[entry.app, default: (0, 0)].cpu += busy
            totals[entry.app, default: (0, 0)].memory += usage.ri_phys_footprint
            entry.cpuTime = cpuTime
            seen[pid] = entry
        }
        last = seen

        var apps: [AppUsage] = []
        for (path, total) in totals {
            let name = names[path] ?? FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
            names[path] = name
            apps.append(AppUsage(id: path, name: name, cpu: elapsed > 0 ? Double(nanoseconds(total.cpu)) / Double(elapsed) : 0,
                                 memory: total.memory))
        }
        return apps.sorted { ($0.cpu, $0.memory) > ($1.cpu, $1.memory) }
    }

    /// Mach time to nanoseconds; on Apple silicon a tick isn't a nanosecond.
    private func nanoseconds(_ ticks: UInt64) -> UInt64 {
        ticks / UInt64(timebase.denom) * UInt64(timebase.numer)
    }

    private static func allProcesses() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        // Room for a few that start in between.
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let found = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        return found > 0 ? Array(pids.prefix(Int(found))) : []
    }

    /// `nil` for processes of other users, which macOS doesn't let us read.
    private static func usage(of pid: pid_t) -> rusage_info_v4? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? info : nil
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }
}

/// The apps using the most, sampled every few seconds while a widget shows them.
@MainActor
@Observable
public final class TopAppsState {
    public private(set) var apps: [AppUsage] = []
    /// Whether a sample has arrived since the widget appeared, so it can say it's measuring before then.
    public private(set) var hasSampled = false

    static let interval: Duration = .seconds(3)

    @ObservationIgnored private let isLive: Bool
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var icons: [String: NSImage] = [:]

    public init() {
        isLive = true
    }

    /// Fixed apps, for tests.
    init(apps: [AppUsage]) {
        isLive = false
        self.apps = apps
        hasSampled = true
    }

    public func beginUse() {
        users += 1
        guard users == 1, isLive else { return }
        hasSampled = false
        task = Task.detached(priority: .utility) { [weak self] in
            var sampler = ProcessSampler()
            _ = sampler.sample()
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.interval, tolerance: .milliseconds(500))
                guard !Task.isCancelled else { return }
                let apps = sampler.sample()
                await self?.publish(apps)
            }
        }
    }

    public func endUse() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 {
            task?.cancel()
            task = nil
        }
    }

    private func publish(_ apps: [AppUsage]) {
        self.apps = apps
        hasSampled = true
    }

    func icon(for app: AppUsage) -> NSImage {
        if let icon = icons[app.id] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: app.id)
        icons[app.id] = icon
        return icon
    }
}

public struct TopAppsWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var sortsByMemory: Bool

        public init(sortsByMemory: Bool = false) {
            self.sortsByMemory = sortsByMemory
        }

        private enum CodingKeys: String, CodingKey { case sortsByMemory }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            sortsByMemory = container.value(.sortsByMemory, default: false)
        }
    }

    public static let kind = "topApps"
    public static let displayName = "Top Apps"
    public static let symbol = "list.number"
    public static let color = Color.indigo
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.mac
    public static let redactedSummary: String? = "Totals, without app names"

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        switch size {
        case .small: [WidgetVariant("list", "List"), WidgetVariant("icons", "Icons")]
        case .medium, .wide: [WidgetVariant("list", "List"), WidgetVariant("columns", "CPU and Memory")]
        case .large: [WidgetVariant("list", "List"), WidgetVariant("columns", "CPU and Memory")]
        }
    }

    static func top(_ apps: [AppUsage], byMemory: Bool, count: Int) -> [AppUsage] {
        Array((byMemory ? apps.sorted { $0.memory > $1.memory } : apps).prefix(count))
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        TopAppsView(options: options, context: context)
    }
}

struct TopAppsView: View {
    @Environment(TopAppsState.self) private var state
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: TopAppsWidget.Options
    let context: WidgetContext

    private var isRedacted: Bool { context.privacy != .full }

    var body: some View {
        Group {
            if !state.hasSampled {
                WidgetPlaceholder(symbol: "list.number", text: "Measuring…")
            } else if isRedacted {
                totals
            } else {
                switch (context.size, context.variant) {
                case (.small, "icons"): icons
                case (_, "columns"): columns
                default: list(count: context.size == .large ? 9 : context.size == .medium ? 4 : 4)
                }
            }
        }
        .onAppear { state.beginUse() }
        .onDisappear { state.endUse() }
    }

    private var metricName: String { options.sortsByMemory ? "Memory" : "CPU" }

    private func value(_ app: AppUsage, memory: Bool) -> String {
        memory ? StatFormat.amount(Double(app.memory), binary: true) : StatFormat.percent(app.cpu)
    }

    private func list(count: Int) -> some View {
        let apps = TopAppsWidget.top(state.apps, byMemory: options.sortsByMemory, count: count)
        let largest = options.sortsByMemory ? Double(apps.first?.memory ?? 1) : max(1, apps.first?.cpu ?? 1)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Top Apps · \(metricName)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer(minLength: 6)
            ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                if index > 0 { Spacer(minLength: 4) }
                HStack(spacing: 8) {
                    icon(app, size: context.size == .small ? 18 : 22)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(app.name).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(value(app, memory: options.sortsByMemory)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.system(size: context.size == .small ? 11 : 13, weight: .semibold))
                        if context.size != .small {
                            ProgressCapsule(fraction: (options.sortsByMemory ? Double(app.memory) : app.cpu) / max(largest, 0.0001),
                                            color: .accent(options.sortsByMemory ? .purple : .blue, monochrome: isMonochrome), height: 4)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private var icons: some View {
        let apps = TopAppsWidget.top(state.apps, byMemory: options.sortsByMemory, count: 4)
        return VStack(spacing: 6) {
            Text(metricName)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(apps) { app in
                    VStack(spacing: 2) {
                        icon(app, size: 38)
                        Text(value(app, memory: options.sortsByMemory))
                            .widgetFont(size: 11, weight: .semibold, design: .rounded)
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(12)
    }

    /// The busiest apps beside the ones using the most memory.
    private var columns: some View {
        let count = context.size == .large ? 9 : 4
        return HStack(alignment: .top, spacing: 14) {
            column("CPU", apps: TopAppsWidget.top(state.apps, byMemory: false, count: count), memory: false)
            Divider().opacity(0.5)
            column("Memory", apps: TopAppsWidget.top(state.apps, byMemory: true, count: count), memory: true)
        }
        .padding(16)
    }

    private func column(_ title: String, apps: [AppUsage], memory: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            ForEach(apps) { app in
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    icon(app, size: 18)
                    Text(app.name).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(value(app, memory: memory)).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.system(size: 12, weight: .semibold))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    /// Without app names, on the lock screen: how much every app uses together.
    private var totals: some View {
        let cpu = state.apps.reduce(0) { $0 + $1.cpu }
        let memory = state.apps.reduce(UInt64(0)) { $0 + $1.memory }
        return VStack(alignment: .leading, spacing: 6) {
            Text("Apps").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).textCase(.uppercase)
            Spacer(minLength: 0)
            Label(StatFormat.percent(cpu), systemImage: "cpu")
            Label(StatFormat.amount(Double(memory), binary: true), systemImage: "memorychip")
        }
        .widgetFont(size: 17, weight: .semibold, design: .rounded)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(16)
    }

    private func icon(_ app: AppUsage, size: CGFloat) -> some View {
        Image(nsImage: state.icon(for: app))
            .resizable()
            .frame(width: size, height: size)
            .saturation(isMonochrome ? 0 : 1)
    }
}
