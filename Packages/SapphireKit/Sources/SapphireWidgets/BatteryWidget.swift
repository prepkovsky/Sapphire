import Foundation
import IOKit.ps
import Observation
import SapphireCore
import SwiftUI

/// The Mac's own battery.
public struct BatteryReading: Hashable, Sendable {
    public var percent: Int
    public var isCharging: Bool
    public var isOnPower: Bool
    /// Until empty on battery, until full while charging. `nil` while macOS is still estimating.
    public var minutesRemaining: Int?

    public init(percent: Int, isCharging: Bool, isOnPower: Bool, minutesRemaining: Int? = nil) {
        self.percent = percent
        self.isCharging = isCharging
        self.isOnPower = isOnPower
        self.minutesRemaining = minutesRemaining
    }

    /// Reads one power source's description from IOKit. Only the internal battery counts.
    static func reading(from description: [String: Any]) -> BatteryReading? {
        guard description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let current = description[kIOPSCurrentCapacityKey] as? Int,
              let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
        else { return nil }
        let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
        let isOnPower = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        let minutes = description[isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
        return BatteryReading(percent: min(100, max(0, current * 100 / maximum)), isCharging: isCharging, isOnPower: isOnPower,
                              minutesRemaining: minutes.flatMap { $0 > 0 ? $0 : nil })
    }

    static func current() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            if let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
               let reading = reading(from: description) {
                return reading
            }
        }
        return nil
    }
}

/// The battery, kept current from IOKit's power notifications while a widget shows it. No polling.
@MainActor
@Observable
public final class BatteryState {
    /// `nil` on a Mac without a battery.
    public private(set) var reading: BatteryReading?

    @ObservationIgnored private var users = 0
    @ObservationIgnored private var runLoopSource: CFRunLoopSource?

    public init() {}

    public func beginUse() {
        users += 1
        if users == 1 { start() }
    }

    public func endUse() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 { stop() }
    }

    private func start() {
        update()
        // The callback gets this object back through `context`. It stays registered only while in use, and the
        // state lives as long as the app, so the unretained pointer is never left dangling.
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let state = Unmanaged<BatteryState>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { state.update() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        runLoopSource = source
    }

    private func stop() {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        runLoopSource = nil
    }

    private func update() {
        let reading = BatteryReading.current()
        if reading != self.reading { self.reading = reading }
    }
}

public struct BatteryWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public init() {}
    }

    public static let kind = "battery"
    public static let displayName = "Battery"
    public static let symbol = "battery.75percent"
    public static let color = Color.green
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.mac

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        [WidgetVariant("ring", "Ring"), WidgetVariant("bar", "Bar")]
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        BatteryView(size: context.size, showsBar: context.variant == "bar")
    }
}

struct BatteryView: View {
    @Environment(BatteryState.self) private var battery
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let size: WidgetSize
    let showsBar: Bool

    var body: some View {
        Group {
            if let reading = battery.reading {
                switch (showsBar, size) {
                case (false, .small): smallRing(reading)
                case (false, _): mediumRing(reading)
                case (true, .small): smallBar(reading)
                case (true, _): mediumBar(reading)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "powerplug.fill").font(.system(size: 34))
                    Text("Power adapter").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
                }
                .padding(16)
            }
        }
        .onAppear { battery.beginUse() }
        .onDisappear { battery.endUse() }
    }

    private func smallRing(_ reading: BatteryReading) -> some View {
        VStack(spacing: 10) {
            ring(reading, diameter: 86)
            Text(status(reading))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(16)
    }

    private func mediumRing(_ reading: BatteryReading) -> some View {
        HStack(spacing: 20) {
            ring(reading, diameter: 104)
            VStack(alignment: .leading, spacing: 4) {
                Text("MacBook").font(.system(size: 20, weight: .semibold))
                Text(status(reading)).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    /// The percentage large, over a bar that empties as the battery does.
    private func smallBar(_ reading: BatteryReading) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: reading.isCharging ? "bolt.fill" : "laptopcomputer")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(reading.isCharging ? .accent(.green, monochrome: isMonochrome) : Color.primary)
            Spacer(minLength: 0)
            Text("\(reading.percent)%")
                .widgetFont(size: 42, weight: .semibold, design: .rounded)
                .monospacedDigit()
            bar(reading, height: 12)
                .padding(.top, 6)
            Text(status(reading))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private func mediumBar(_ reading: BatteryReading) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("MacBook").font(.system(size: 20, weight: .semibold))
                Spacer(minLength: 0)
                Text("\(reading.percent)%")
                    .widgetFont(size: 36, weight: .semibold, design: .rounded)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            bar(reading, height: 18)
            HStack(spacing: 5) {
                if reading.isCharging {
                    Image(systemName: "bolt.fill").foregroundStyle(Color.accent(.green, monochrome: isMonochrome))
                }
                Text(status(reading)).foregroundStyle(.secondary)
            }
            .font(.system(size: 15, weight: .medium))
            .padding(.top, 10)
        }
        .padding(20)
    }

    private func bar(_ reading: BatteryReading, height: CGFloat) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.15))
                Capsule()
                    .fill(color(reading))
                    .frame(width: max(height, proxy.size.width * CGFloat(reading.percent) / 100))
            }
        }
        .frame(height: height)
    }

    private func ring(_ reading: BatteryReading, diameter: CGFloat) -> some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.15), lineWidth: 8)
            Circle()
                .trim(from: 0, to: CGFloat(reading.percent) / 100)
                .stroke(color(reading), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                if reading.isCharging {
                    Image(systemName: "bolt.fill").font(.system(size: 13, weight: .bold))
                }
                Text("\(reading.percent)%")
                    .widgetFont(size: diameter * 0.24, weight: .semibold, design: .rounded)
                    .monospacedDigit()
            }
        }
        .frame(width: diameter, height: diameter)
    }

    private func color(_ reading: BatteryReading) -> Color {
        if reading.isCharging || reading.isOnPower { return .accent(.green, monochrome: isMonochrome) }
        return reading.percent <= 20 ? .accent(.red, monochrome: isMonochrome) : .primary
    }

    private func status(_ reading: BatteryReading) -> String {
        if reading.isCharging {
            return reading.minutesRemaining.map { "Full in \(Self.duration($0))" } ?? "Charging"
        }
        if reading.isOnPower { return "On power" }
        return reading.minutesRemaining.map { "\(Self.duration($0)) left" } ?? "On battery"
    }

    private static func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }
}
