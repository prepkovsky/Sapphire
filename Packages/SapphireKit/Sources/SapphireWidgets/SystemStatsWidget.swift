import Foundation
import SapphireCore
import SwiftUI

/// What the System widget can show.
public enum SystemMetric: String, CaseIterable, Sendable {
    case cpu, memory, storage, network

    public var displayName: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .storage: "Storage"
        case .network: "Network"
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .storage: "internaldrive"
        case .network: "network"
        }
    }

    /// Storage changes too slowly to be worth a graph.
    var hasGraph: Bool { self != .storage }
}

public struct SystemStatsWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var showsCPU: Bool
        public var showsMemory: Bool
        public var showsStorage: Bool
        public var showsNetwork: Bool
        /// Network speeds in bits per second, as internet plans and speed tests give them, rather than bytes.
        public var showsBits: Bool

        public init(showsCPU: Bool = true, showsMemory: Bool = true, showsStorage: Bool = true, showsNetwork: Bool = true,
                    showsBits: Bool = false) {
            self.showsCPU = showsCPU
            self.showsMemory = showsMemory
            self.showsStorage = showsStorage
            self.showsNetwork = showsNetwork
            self.showsBits = showsBits
        }

        private enum CodingKeys: String, CodingKey {
            case showsCPU, showsMemory, showsStorage, showsNetwork, showsBits
        }

        /// Missing keys take their defaults, so options saved before a setting existed still load.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            showsCPU = try container.decodeIfPresent(Bool.self, forKey: .showsCPU) ?? true
            showsMemory = try container.decodeIfPresent(Bool.self, forKey: .showsMemory) ?? true
            showsStorage = try container.decodeIfPresent(Bool.self, forKey: .showsStorage) ?? true
            showsNetwork = try container.decodeIfPresent(Bool.self, forKey: .showsNetwork) ?? true
            showsBits = try container.decodeIfPresent(Bool.self, forKey: .showsBits) ?? false
        }

        public func shows(_ metric: SystemMetric) -> Bool {
            switch metric {
            case .cpu: showsCPU
            case .memory: showsMemory
            case .storage: showsStorage
            case .network: showsNetwork
            }
        }

        public mutating func setShows(_ shows: Bool, _ metric: SystemMetric) {
            switch metric {
            case .cpu: showsCPU = shows
            case .memory: showsMemory = shows
            case .storage: showsStorage = shows
            case .network: showsNetwork = shows
            }
        }

        /// What the widget shows, in order. All of it if everything was turned off, so it's never empty.
        public var metrics: [SystemMetric] {
            let shown = SystemMetric.allCases.filter(shows)
            return shown.isEmpty ? SystemMetric.allCases : shown
        }
    }

    public static let kind = "system"
    public static let displayName = "System"
    public static let symbol = "gauge.with.dots.needle.33percent"
    public static let color = Color.blue
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.mac

    /// The ways the widget can be laid out. The names are stored in layout files, so they never change.
    enum Layout: String {
        case rings, list, gauges, bars, graphs, dashboard

        static func offered(at size: WidgetSize) -> [Layout] {
            switch size {
            case .small: [.rings, .list]
            case .medium, .wide: [.gauges, .bars, .graphs]
            case .large: [.dashboard, .graphs]
            }
        }

        var variant: WidgetVariant {
            switch self {
            case .rings: WidgetVariant(rawValue, "Rings")
            case .list: WidgetVariant(rawValue, "List")
            case .gauges: WidgetVariant(rawValue, "Gauges")
            case .bars: WidgetVariant(rawValue, "Bars")
            case .graphs: WidgetVariant(rawValue, "Graphs")
            case .dashboard: WidgetVariant(rawValue, "Dashboard")
            }
        }
    }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        Layout.offered(at: size).map(\.variant)
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        SystemStatsView(options: options, context: context)
    }
}

struct SystemStatsView: View {
    @Environment(SystemStatsState.self) private var stats
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: SystemStatsWidget.Options
    let context: WidgetContext

    private typealias Layout = SystemStatsWidget.Layout

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { stats.beginUse() }
            .onDisappear { stats.endUse() }
    }

    @ViewBuilder
    private var content: some View {
        switch (context.size, Layout(rawValue: context.variant)) {
        case (.small, .list): list(compact: true)
        case (.small, _): rings
        case (.large, .graphs): graphs(limit: 3)
        case (.large, _): dashboard
        case (_, .bars): list(compact: false)
        case (_, .graphs): graphs(limit: 2)
        default: gauges
        }
    }

    private var metrics: [SystemMetric] { options.metrics }

    // MARK: Layouts

    /// Small: a ring for each figure, two by two, or one large ring.
    private var rings: some View {
        let rows = stride(from: 0, to: metrics.count, by: 2).map { Array(metrics[$0..<min($0 + 2, metrics.count)]) }
        let diameter: CGFloat = metrics.count == 1 ? 104 : 52
        return VStack(spacing: 10) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(row, id: \.self) { metric in
                        VStack(spacing: 4) {
                            gauge(metric, diameter: diameter, compact: true)
                            Text(metric.displayName)
                                .font(.system(size: metrics.count == 1 ? 13 : 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(14)
    }

    /// Medium: a gauge for each figure in a row, with what it means underneath.
    private var gauges: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(metrics, id: \.self) { metric in
                VStack(spacing: 8) {
                    gauge(metric, diameter: 64, compact: false)
                    VStack(spacing: 1) {
                        Text(metric.displayName)
                            .font(.system(size: 12, weight: .semibold))
                        Text(detail(metric) ?? " ")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 18)
    }

    /// A row for each figure with a bar, or for the network its speeds.
    private func list(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(metrics.enumerated()), id: \.element) { index, metric in
                if index > 0 { Spacer(minLength: 0) }
                listRow(metric, compact: compact)
            }
        }
        .padding(compact ? 14 : 18)
    }

    private func listRow(_ metric: SystemMetric, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            HStack(spacing: 5) {
                Image(systemName: metric.symbol)
                    .font(.system(size: compact ? 10 : 12, weight: .semibold))
                    .frame(width: compact ? 14 : 16)
                if !compact || metric != .network {
                    Text(metric.displayName)
                        .font(.system(size: compact ? 11 : 13, weight: .semibold))
                }
                Spacer(minLength: 4)
                if metric == .network {
                    networkSpeeds(fontSize: compact ? 10 : 12, inLine: true)
                } else {
                    Text(compact ? value(metric) : [detail(metric), value(metric)].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: compact ? 11 : 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if metric == .network {
                networkGraph.frame(height: compact ? 6 : 8)
            } else {
                bar(fraction(metric), color: color(metric), height: compact ? 6 : 8)
            }
        }
    }

    /// A graph for each figure that changes quickly, as many as fit; storage, if shown, gets a bar underneath.
    @ViewBuilder
    private func graphs(limit: Int) -> some View {
        let graphed = Array(metrics.filter(\.hasGraph).prefix(limit))
        if graphed.isEmpty {
            list(compact: false)
        } else if context.size == .large {
            VStack(spacing: 12) {
                ForEach(graphed, id: \.self) { graphPanel($0) }
                if metrics.contains(.storage) { listRow(.storage, compact: false) }
            }
            .padding(18)
        } else {
            HStack(spacing: 14) {
                ForEach(graphed, id: \.self) { graphPanel($0) }
            }
            .padding(16)
        }
    }

    /// Large: rings for the processor, memory and storage, and the network's graph underneath.
    private var dashboard: some View {
        let ringed = metrics.filter { $0 != .network }
        let graphed = metrics.contains(.network) ? SystemMetric.network : ringed.first(where: \.hasGraph)
        return VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("System").font(.system(size: 17, weight: .semibold))
                Spacer()
                Text(Self.uptime(ProcessInfo.processInfo.systemUptime))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            if !ringed.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(ringed, id: \.self) { metric in
                        VStack(spacing: 8) {
                            gauge(metric, diameter: 84, compact: false)
                            VStack(spacing: 1) {
                                Text(metric.displayName).font(.system(size: 13, weight: .semibold))
                                Text(detail(metric) ?? " ")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            if let graphed {
                graphPanel(graphed)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(18)
    }

    // MARK: Pieces

    /// A ring filled as far as the figure goes, or for the network, its two speeds.
    @ViewBuilder
    private func gauge(_ metric: SystemMetric, diameter: CGFloat, compact: Bool) -> some View {
        if metric == .network {
            networkSpeeds(fontSize: compact ? 10 : 12, inLine: false)
                .frame(width: compact ? 70 : diameter + 16, height: diameter)
        } else {
            let fraction = fraction(metric)
            ZStack {
                Circle().stroke(.primary.opacity(0.15), lineWidth: diameter * 0.1)
                Circle()
                    .trim(from: 0, to: fraction ?? 0)
                    .stroke(color(metric), style: StrokeStyle(lineWidth: diameter * 0.1, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(fraction.map(StatFormat.percent) ?? "–")
                    .widgetFont(size: diameter * 0.26, weight: .semibold, design: .rounded)
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, diameter * 0.14)
            }
            .frame(width: diameter, height: diameter)
        }
    }

    private func networkSpeeds(fontSize: CGFloat, inLine: Bool) -> some View {
        let layout = inLine ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        return layout {
            speed(stats.network?.download, symbol: "arrow.down", color: downloadColor, fontSize: fontSize)
            speed(stats.network?.upload, symbol: "arrow.up", color: uploadColor, fontSize: fontSize)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func speed(_ rate: Double?, symbol: String, color: Color, fontSize: CGFloat) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: fontSize * 0.85, weight: .bold))
                .foregroundStyle(color)
            Text(rate.map { StatFormat.rate($0, inBits: options.showsBits) } ?? "–")
                .widgetFont(size: fontSize, weight: .semibold, design: .rounded)
                .monospacedDigit()
        }
    }

    /// A figure's name and latest value over its last two minutes.
    private func graphPanel(_ metric: SystemMetric) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: metric.symbol).font(.system(size: 12, weight: .semibold))
                Text(metric.displayName).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 4)
                if metric == .network {
                    networkSpeeds(fontSize: 11, inLine: true)
                } else {
                    Text(value(metric))
                        .widgetFont(size: 13, weight: .semibold, design: .rounded)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Group {
                switch metric {
                case .cpu: UsageGraph(values: stats.cpuHistory.values, maximum: 1, color: color(.cpu))
                case .memory: UsageGraph(values: stats.memoryHistory.values, maximum: 1, color: color(.memory))
                default: networkGraph
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    /// Download as a filled graph, upload as a line over it, on a scale that fits the fastest of either.
    private var networkGraph: some View {
        let download = stats.downloadHistory.values, upload = stats.uploadHistory.values
        let maximum = max(10_000, (download + upload).max() ?? 0)
        return UsageGraph(values: download, maximum: maximum, color: downloadColor, line: upload, lineColor: uploadColor)
    }

    private func bar(_ fraction: Double?, color: Color, height: CGFloat) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.15))
                if let fraction {
                    Capsule()
                        .fill(color)
                        .frame(width: max(height, proxy.size.width * fraction))
                }
            }
        }
        .frame(height: height)
    }

    // MARK: Figures

    private func fraction(_ metric: SystemMetric) -> Double? {
        switch metric {
        case .cpu: stats.cpu
        case .memory: stats.memory?.fraction
        case .storage: stats.storage?.usedFraction
        case .network: nil
        }
    }

    private func value(_ metric: SystemMetric) -> String {
        fraction(metric).map(StatFormat.percent) ?? "–"
    }

    /// The figure in its own units, where there are any.
    private func detail(_ metric: SystemMetric) -> String? {
        switch metric {
        case .cpu: nil
        case .memory: stats.memory.map { "\(StatFormat.amount(Double($0.used), binary: true)) of \(StatFormat.amount(Double($0.total), binary: true))" }
        case .storage: stats.storage.map { "\(StatFormat.amount(Double($0.available))) free" }
        case .network: nil
        }
    }

    /// Red when nearly full or flat out.
    private func color(_ metric: SystemMetric) -> Color {
        if let fraction = fraction(metric), fraction >= 0.9 { return .accent(.red, monochrome: isMonochrome) }
        return switch metric {
        case .cpu: .accent(.blue, monochrome: isMonochrome)
        case .memory: .accent(.green, monochrome: isMonochrome)
        case .storage: .accent(.orange, monochrome: isMonochrome)
        case .network: downloadColor
        }
    }

    private var downloadColor: Color { .accent(.cyan, monochrome: isMonochrome) }
    /// Dimmer in monochrome, to tell it from download.
    private var uploadColor: Color { isMonochrome ? .primary.opacity(0.55) : .pink }

    /// "Up 3 d 4 h", "Up 5 h 12 min".
    nonisolated static func uptime(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60, hours = minutes / 60, days = hours / 24
        if days > 0 { return "Up \(days) d \(hours % 24) h" }
        if hours > 0 { return "Up \(hours) h \(minutes % 60) min" }
        return "Up \(minutes) min"
    }
}

/// The last two minutes of a figure, newest on the right, filled underneath; optionally a second figure as a line
/// over it.
struct UsageGraph: View {
    let values: [Double]
    let maximum: Double
    let color: Color
    var line: [Double] = []
    var lineColor: Color = .clear

    var body: some View {
        ZStack {
            GraphShape(values: values, maximum: maximum, closed: true)
                .fill(LinearGradient(colors: [color.opacity(0.45), color.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            GraphShape(values: values, maximum: maximum, closed: false)
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if !line.isEmpty {
                GraphShape(values: line, maximum: maximum, closed: false)
                    .stroke(lineColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .padding(.vertical, 1)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Points spaced for a full graph's worth of values, so a graph fills in from the right as values arrive.
struct GraphShape: Shape {
    let values: [Double]
    let maximum: Double
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, maximum > 0 else { return path }
        let step = rect.width / CGFloat(RecentValues.capacity - 1)
        let start = rect.maxX - step * CGFloat(values.count - 1)
        for (index, value) in values.enumerated() {
            let point = CGPoint(x: start + step * CGFloat(index),
                                y: rect.maxY - rect.height * CGFloat(min(1, max(0, value / maximum))))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: start, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
