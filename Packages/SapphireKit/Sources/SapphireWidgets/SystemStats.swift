import Darwin
import Foundation
import Observation

/// The processors' time counters since boot, added up over every core.
struct CPUTicks: Equatable, Sendable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32

    /// The share of time the processors were busy since `earlier`, from 0 to 1. The counters are 32 bits and wrap
    /// after weeks of uptime; subtracting with wrapping keeps the difference right across a wrap.
    func usage(since earlier: CPUTicks) -> Double? {
        let busy = UInt64(user &- earlier.user) + UInt64(system &- earlier.system) + UInt64(nice &- earlier.nice)
        let total = busy + UInt64(idle &- earlier.idle)
        guard total > 0 else { return nil }
        return Double(busy) / Double(total)
    }

    static func current() -> CPUTicks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(machHost, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks
        return CPUTicks(user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
    }
}

/// Memory in use the way Activity Monitor counts it: app memory, wired and compressed.
public struct MemoryUsage: Equatable, Sendable {
    public var used: UInt64
    public var total: UInt64

    public var fraction: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }

    /// From the kernel's page counts. Purgeable pages can be dropped at any moment, so they don't count as used.
    init(appPages: UInt64, purgeablePages: UInt64, wiredPages: UInt64, compressedPages: UInt64, pageSize: UInt64, total: UInt64) {
        used = (appPages - min(purgeablePages, appPages) + wiredPages + compressedPages) * pageSize
        self.total = total
    }

    static func current() -> MemoryUsage? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(machHost, HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(machHost, &pageSize) == KERN_SUCCESS else { return nil }
        return MemoryUsage(appPages: UInt64(stats.internal_page_count), purgeablePages: UInt64(stats.purgeable_count),
                           wiredPages: UInt64(stats.wire_count), compressedPages: UInt64(stats.compressor_page_count),
                           pageSize: UInt64(pageSize), total: ProcessInfo.processInfo.physicalMemory)
    }
}

/// The startup disk, as Finder counts it: space that macOS would free for something important, such as caches,
/// counts as available.
public struct StorageUsage: Equatable, Sendable {
    public var available: Int64
    public var total: Int64

    public var usedFraction: Double { total > 0 ? min(1, max(0, 1 - Double(available) / Double(total))) : 0 }

    /// Can take a moment, so it's read away from the main thread.
    static func current() -> StorageUsage? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0,
              let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return StorageUsage(available: available, total: Int64(total))
    }
}

/// Bytes received and sent since boot over the Mac's own network connections.
struct NetworkTotals: Equatable, Sendable {
    var received: UInt64
    var sent: UInt64

    /// Bytes per second since `earlier`. The counters start again when a connection goes away, such as Wi-Fi
    /// turning off; that interval reads as nothing moved.
    func rates(since earlier: NetworkTotals, over seconds: Double) -> NetworkRates {
        guard seconds > 0, received >= earlier.received, sent >= earlier.sent else { return NetworkRates(download: 0, upload: 0) }
        return NetworkRates(download: Double(received - earlier.received) / seconds, upload: Double(sent - earlier.sent) / seconds)
    }

    /// Wi-Fi and Ethernet, which are named `en` followed by a number. Not the loopback, which never leaves the Mac,
    /// and not VPN tunnels, whose traffic also goes over one of those and would count twice.
    static func counts(interfaceNamed name: String, flags: Int32) -> Bool {
        name.hasPrefix("en") && flags & IFF_UP != 0 && flags & IFF_LOOPBACK == 0
    }

    /// From the routing table's interface list. Its 64-bit counters don't wrap after 4 GB, as `getifaddrs`' do.
    static func current() -> NetworkTotals? {
        var totals = NetworkTotals(received: 0, sent: 0)
        let found = eachInterface { name, message in
            if counts(interfaceNamed: name, flags: message.ifm_flags) {
                totals.received += message.ifm_data.ifi_ibytes
                totals.sent += message.ifm_data.ifi_obytes
            }
        }
        return found ? totals : nil
    }

    /// Every interface's name by its index, read from the list alone, for tests.
    static func interfaceNames() -> [Int: String] {
        var names: [Int: String] = [:]
        _ = eachInterface(looksUpMissingNames: false) { name, message in names[Int(message.ifm_index)] = name }
        return names
    }

    /// Calls `body` with each interface's name and counters. Returns `false` if the list can't be read.
    private static func eachInterface(looksUpMissingNames: Bool = true, _ body: (String, if_msghdr2) -> Void) -> Bool {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return false }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return false }
        buffer.withUnsafeBytes { raw in
            let raw = UnsafeRawBufferPointer(rebasing: raw[..<min(length, raw.count)])
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= raw.count {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0 else { break }
                let end = min(offset + messageLength, raw.count)
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= end {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let name = linkName(in: raw, at: offset + MemoryLayout<if_msghdr2>.size, end: end)
                        ?? (looksUpMissingNames ? indexName(Int(message.ifm_index)) : nil)
                    if let name { body(name, message) }
                }
                offset += messageLength
            }
        }
        return true
    }

    /// The interface's name from the link-level address that follows its counters in the list, so it doesn't have
    /// to be looked up: `if_indextoname` reads the whole interface list again for each one.
    private static func linkName(in raw: UnsafeRawBufferPointer, at offset: Int, end: Int) -> String? {
        // A `sockaddr_dl`: its length, family, index (2 bytes), type, name length, address and selector lengths,
        // then the name.
        let nameStart = offset + 8
        guard nameStart <= end, Int32(raw.load(fromByteOffset: offset + 1, as: UInt8.self)) == AF_LINK else { return nil }
        let nameLength = Int(raw.load(fromByteOffset: offset + 5, as: UInt8.self))
        guard nameLength > 0, nameStart + nameLength <= end else { return nil }
        return String(decoding: UnsafeRawBufferPointer(rebasing: raw[nameStart..<nameStart + nameLength]), as: UTF8.self)
    }

    private static func indexName(_ index: Int) -> String? {
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        return name.withUnsafeMutableBufferPointer { buffer in
            if_indextoname(UInt32(index), buffer.baseAddress).map { String(cString: $0) }
        }
    }
}

public struct NetworkRates: Equatable, Sendable {
    /// Bytes per second.
    public var download: Double
    public var upload: Double
}

/// The latest values of one figure, oldest first, for a graph.
public struct RecentValues: Equatable, Sendable {
    public static let capacity = 60
    public private(set) var values: [Double] = []

    mutating func append(_ value: Double) {
        values.append(value)
        if values.count > Self.capacity { values.removeFirst(values.count - Self.capacity) }
    }
}

/// Requested once: each `mach_host_self()` call takes another reference to the port.
private let machHost = mach_host_self()

/// The Mac's processor, memory, startup disk and network, sampled every 2 seconds while a widget shows them, and not
/// at all otherwise. Unlike the battery, these have nothing to notify about, and the network's speed and the
/// processor's load only exist as the difference between two readings. A sample costs well under a millisecond.
@MainActor
@Observable
public final class SystemStatsState {
    /// The processors' load over the last interval, from 0 to 1. `nil` until there are two readings.
    public private(set) var cpu: Double?
    public private(set) var memory: MemoryUsage?
    public private(set) var storage: StorageUsage?
    /// `nil` until there are two readings.
    public private(set) var network: NetworkRates?
    public private(set) var cpuHistory = RecentValues()
    public private(set) var memoryHistory = RecentValues()
    public private(set) var downloadHistory = RecentValues()
    public private(set) var uploadHistory = RecentValues()

    /// How often widgets update. Graphs then span two minutes.
    public static let interval: Duration = .seconds(2)
    /// The disk fills slowly, and reading it takes longer.
    static let storageInterval: Duration = .seconds(60)

    @ObservationIgnored private let isLive: Bool
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var lastTicks: CPUTicks?
    @ObservationIgnored private var lastTotals: (totals: NetworkTotals, at: ContinuousClock.Instant)?
    @ObservationIgnored private var storageReadAt: ContinuousClock.Instant?

    public init() {
        isLive = true
    }

    /// Fixed figures that are never sampled, for tests.
    init(cpu: Double?, memory: MemoryUsage?, storage: StorageUsage?, network: NetworkRates?, history: [(cpu: Double, memory: Double, download: Double, upload: Double)]) {
        isLive = false
        self.cpu = cpu
        self.memory = memory
        self.storage = storage
        self.network = network
        for point in history {
            cpuHistory.append(point.cpu)
            memoryHistory.append(point.memory)
            downloadHistory.append(point.download)
            uploadHistory.append(point.upload)
        }
    }

    public func beginUse() {
        users += 1
        if users == 1, isLive { start() }
    }

    public func endUse() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 { stop() }
    }

    private func start() {
        // Figures from before a pause would leave a gap in the graphs.
        cpuHistory = RecentValues()
        memoryHistory = RecentValues()
        downloadHistory = RecentValues()
        uploadHistory = RecentValues()
        lastTicks = nil
        lastTotals = nil
        task = Task { [weak self] in
            self?.sample()
            // The first reading has nothing to compare with, so the second comes sooner.
            try? await Task.sleep(for: .seconds(1))
            while !Task.isCancelled {
                guard let self else { return }
                self.sample()
                try? await Task.sleep(for: Self.interval, tolerance: .milliseconds(500))
            }
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
    }

    private func sample() {
        let now = ContinuousClock.now
        if let ticks = CPUTicks.current() {
            if let lastTicks, let usage = ticks.usage(since: lastTicks) {
                cpu = usage
                cpuHistory.append(usage)
            }
            lastTicks = ticks
        }
        if let memory = MemoryUsage.current() {
            if memory != self.memory { self.memory = memory }
            memoryHistory.append(memory.fraction)
        }
        if let totals = NetworkTotals.current() {
            if let lastTotals {
                let rates = totals.rates(since: lastTotals.totals, over: (now - lastTotals.at) / .seconds(1))
                network = rates
                downloadHistory.append(rates.download)
                uploadHistory.append(rates.upload)
            }
            lastTotals = (totals, now)
        }
        if storageReadAt.map({ now - $0 >= Self.storageInterval }) ?? true {
            storageReadAt = now
            Task { [weak self] in
                let storage = await Task.detached(priority: .utility) { StorageUsage.current() }.value
                if let self, storage != self.storage { self.storage = storage }
            }
        }
    }
}

/// How the widget writes its figures: short enough for a small widget.
enum StatFormat {
    /// "34%".
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    /// "1.2 MB/s" or, in bits, "9.6 Mb/s". Decimal units, as Finder and internet plans use.
    static func rate(_ bytesPerSecond: Double, inBits: Bool, locale: Locale = .current) -> String {
        let units = inBits ? ["kb/s", "Mb/s", "Gb/s"] : ["KB/s", "MB/s", "GB/s"]
        return scaled((inBits ? bytesPerSecond * 8 : bytesPerSecond) / 1000, units: units, locale: locale)
    }

    /// "12 GB", "8.4 GB". Memory comes in binary units, so a Mac with 16 GB of it, as it's sold and as Activity
    /// Monitor shows it, doesn't read as 17 GB; disks are sold and shown by Finder in decimal ones.
    static func amount(_ bytes: Double, binary: Bool = false, locale: Locale = .current) -> String {
        let base: Double = binary ? 1024 : 1000
        return scaled(bytes / base, units: ["KB", "MB", "GB", "TB"], base: base, locale: locale)
    }

    /// One decimal below 10, so a figure keeps about the same width as it changes.
    private static func scaled(_ value: Double, units: [String], base: Double = 1000, locale: Locale) -> String {
        var value = max(0, value)
        var unit = 0
        while value >= 999.5, unit < units.count - 1 {
            value /= base
            unit += 1
        }
        let digits = value < 9.95 ? 1 : 0
        return "\(value.formatted(.number.precision(.fractionLength(digits)).locale(locale))) \(units[unit])"
    }
}
