import Foundation
import SapphireCore
import Testing
@testable import SapphireWidgets

struct SystemStatsTests {
    @Test func cpuUsageIsTheBusyShareOfTicks() throws {
        let earlier = CPUTicks(user: 100, system: 50, idle: 800, nice: 50)
        let later = CPUTicks(user: 160, system: 70, idle: 900, nice: 70)
        // 100 busy ticks out of 200.
        #expect(try #require(later.usage(since: earlier)) == 0.5)
        #expect(earlier.usage(since: earlier) == nil)
    }

    @Test func cpuUsageSurvivesTheCountersWrapping() throws {
        let earlier = CPUTicks(user: .max - 9, system: 0, idle: .max - 29, nice: 0)
        let later = CPUTicks(user: 10, system: 0, idle: 10, nice: 0)
        // 20 busy ticks and 40 idle ones across the wrap.
        #expect(abs(try #require(later.usage(since: earlier)) - 1.0 / 3) < 0.0001)
    }

    @Test func memoryCountsAppWiredAndCompressedPages() {
        let usage = MemoryUsage(appPages: 1000, purgeablePages: 200, wiredPages: 300, compressedPages: 100, pageSize: 16384,
                                total: 16384 * 4000)
        #expect(usage.used == 1200 * 16384)
        #expect(usage.fraction == 0.3)
        #expect(MemoryUsage(appPages: 10, purgeablePages: 50, wiredPages: 0, compressedPages: 0, pageSize: 1, total: 100).used == 0)
    }

    @Test func storageCountsWhatsNotAvailable() {
        #expect(StorageUsage(available: 250, total: 1000).usedFraction == 0.75)
        #expect(StorageUsage(available: 0, total: 0).usedFraction == 0)
    }

    @Test func networkRatesComeFromTheDifference() {
        let earlier = NetworkTotals(received: 1_000_000, sent: 200_000)
        let later = NetworkTotals(received: 3_000_000, sent: 300_000)
        #expect(later.rates(since: earlier, over: 2) == NetworkRates(download: 1_000_000, upload: 50_000))
        // A connection went away and its counters with it.
        #expect(earlier.rates(since: later, over: 2) == NetworkRates(download: 0, upload: 0))
    }

    @Test func countsOnlyWiFiAndEthernet() {
        let up = IFF_UP
        #expect(NetworkTotals.counts(interfaceNamed: "en0", flags: up))
        #expect(!NetworkTotals.counts(interfaceNamed: "en0", flags: 0))
        #expect(!NetworkTotals.counts(interfaceNamed: "lo0", flags: up | IFF_LOOPBACK))
        #expect(!NetworkTotals.counts(interfaceNamed: "utun3", flags: up))
        #expect(!NetworkTotals.counts(interfaceNamed: "awdl0", flags: up))
    }

    @Test func keepsTwoMinutesOfValues() {
        var recent = RecentValues()
        for value in 0..<100 { recent.append(Double(value)) }
        #expect(recent.values.count == RecentValues.capacity)
        #expect(recent.values.first == 40)
        #expect(recent.values.last == 99)
    }

    @Test func formatsFiguresCompactly() {
        let locale = Locale(identifier: "en_US")
        #expect(StatFormat.percent(0.344) == "34%")
        #expect(StatFormat.rate(0, inBits: false, locale: locale) == "0.0 KB/s")
        #expect(StatFormat.rate(1_234_000, inBits: false, locale: locale) == "1.2 MB/s")
        #expect(StatFormat.rate(340_000, inBits: false, locale: locale) == "340 KB/s")
        #expect(StatFormat.rate(999_700, inBits: false, locale: locale) == "1.0 MB/s")
        #expect(StatFormat.rate(1_250_000, inBits: true, locale: locale) == "10 Mb/s")
        #expect(StatFormat.amount(8_400_000_000, locale: locale) == "8.4 GB")
        #expect(StatFormat.amount(245_000_000_000, locale: locale) == "245 GB")
        #expect(StatFormat.amount(2_000_000_000_000, locale: locale) == "2.0 TB")
        #expect(StatFormat.amount(17_179_869_184, binary: true, locale: locale) == "16 GB")
        #expect(StatFormat.amount(9_019_431_321, binary: true, locale: locale) == "8.4 GB")
    }

    @Test func formatsUptime() {
        #expect(SystemStatsView.uptime(5 * 60) == "Up 5 min")
        #expect(SystemStatsView.uptime(3 * 3600 + 12 * 60) == "Up 3 h 12 min")
        #expect(SystemStatsView.uptime(2 * 86400 + 5 * 3600) == "Up 2 d 5 h")
    }

    @Test func optionsLoadWhenOlderAndNeverShowNothing() throws {
        #expect(try JSONValue.emptyObject.decode(SystemStatsWidget.Options.self) == .init())
        var options = SystemStatsWidget.Options()
        #expect(options.metrics == SystemMetric.allCases)
        options.setShows(false, .cpu)
        options.setShows(false, .storage)
        #expect(options.metrics == [.memory, .network])
        for metric in SystemMetric.allCases { options.setShows(false, metric) }
        #expect(options.metrics == SystemMetric.allCases)
    }

    /// Reads the real Mac, so it only checks that each figure comes back and makes sense.
    @Test func readsThisMac() throws {
        #expect(CPUTicks.current() != nil)
        let memory = try #require(MemoryUsage.current())
        #expect(memory.total > 0 && memory.used > 0 && memory.used <= memory.total)
        let storage = try #require(StorageUsage.current())
        #expect(storage.total > 0 && storage.available >= 0)
        #expect(NetworkTotals.current() != nil)
        // Names read from the list are those macOS gives each interface.
        let names = NetworkTotals.interfaceNames()
        #expect(!names.isEmpty)
        for (index, name) in names {
            var buffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
            let expected = buffer.withUnsafeMutableBufferPointer { if_indextoname(UInt32(index), $0.baseAddress).map { String(cString: $0) } }
            #expect(name == expected)
        }
    }
}
