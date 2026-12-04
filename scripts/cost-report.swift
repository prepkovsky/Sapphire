// Adds up what Sapphire cost in each state, from the entries its cost log writes each time the Mac locks, unlocks
// or turns its screen off (Sapphire/App/CostLog.swift). Run it with how far back to look, 1d unless given:
//
//     swift scripts/cost-report.swift 3d
//
// The budget (PLAN.md, 3.5): about 0% CPU at idle and under 100 MB of memory.

import Foundation

let since = CommandLine.arguments.dropFirst().first ?? "1d"

let log = Process()
log.executableURL = URL(filePath: "/usr/bin/log")
log.arguments = ["show", "--last", since, "--style", "compact",
                 "--predicate", #"subsystem == "dev.patrikrepkovsky.sapphire" AND category == "Cost""#]
let pipe = Pipe()
log.standardOutput = pipe
try log.run()
let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
log.waitUntilExit()

struct Totals {
    var periods = 0
    var seconds = 0.0
    var cpuSeconds = 0.0
    var helperCPUSeconds = 0.0
    var maxMemory = 0.0
    var maxHelperMemory = 0.0
    var maxWidgets = 0
}

var totals: [String: Totals] = [:]
for line in output.split(separator: "\n") {
    guard let start = line.range(of: "cost state=") else { continue }
    var fields: [String: String] = [:]
    for pair in line[start.upperBound...].split(separator: " ") {
        let parts = pair.split(separator: "=", maxSplits: 1)
        if parts.count == 2 { fields[String(parts[0])] = String(parts[1]) }
    }
    let state = String(line[start.upperBound...].prefix { $0 != " " })
    guard let seconds = fields["seconds"].flatMap(Double.init), seconds > 0 else { continue }
    let number = { (key: String) in fields[key].flatMap(Double.init) ?? 0 }
    var total = totals[state, default: Totals()]
    total.periods += 1
    total.seconds += seconds
    total.cpuSeconds += number("cpu") / 100 * seconds
    total.helperCPUSeconds += number("helperCPU") / 100 * seconds
    total.maxMemory = max(total.maxMemory, number("memory"))
    total.maxHelperMemory = max(total.maxHelperMemory, number("helperMemory"))
    let widgets = state == "locked" ? number("lockScreenWidgets") : number("desktopWidgets")
    total.maxWidgets = max(total.maxWidgets, Int(widgets))
    totals[state] = total
}

guard !totals.isEmpty else {
    print("No cost entries in the last \(since). Sapphire writes one each time the Mac locks, unlocks or turns its screen off.")
    exit(0)
}

func duration(_ seconds: Double) -> String {
    seconds >= 3600 ? String(format: "%.1f h", seconds / 3600)
        : seconds >= 60 ? String(format: "%.0f min", seconds / 60) : String(format: "%.0f s", seconds)
}

func padded(_ text: String, _ width: Int) -> String {
    text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
}

print("Sapphire's cost over the last \(since), by state (CPU averaged over the time; memory at its highest)\n")
print(padded("State", 10) + padded("Time", 12) + padded("Periods", 9) + padded("CPU", 9) + padded("Memory", 10)
      + padded("Helpers CPU", 13) + padded("Helpers memory", 16) + "Widgets shown")
for state in ["unlocked", "locked", "off"] + totals.keys.filter({ !["unlocked", "locked", "off"].contains($0) }).sorted() {
    guard let total = totals[state] else { continue }
    print(padded(state, 10) + padded(duration(total.seconds), 12) + padded("\(total.periods)", 9)
          + padded(String(format: "%.2f%%", total.cpuSeconds / total.seconds * 100), 9)
          + padded(String(format: "%.0f MB", total.maxMemory), 10)
          + padded(String(format: "%.2f%%", total.helperCPUSeconds / total.seconds * 100), 13)
          + padded(String(format: "%.0f MB", total.maxHelperMemory), 16)
          + "up to \(total.maxWidgets)")
}
print("\n\"Widgets shown\" counts the lock screen's while locked and the desktop's otherwise. \"off\" is while the display")
print("sleeps, the screen saver runs or another user has the Mac, when nothing should run.")
