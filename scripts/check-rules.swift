// Checks the rules in AGENTS.md that can be checked by reading the code. CI runs it on every push and pull request.
// Run it from anywhere in the repository with:
//
//     swift scripts/check-rules.swift
//
// When a rule has to change, change it here in the same commit, so the change gets reviewed along with the code.

import Foundation

let skyLightBridge = "Packages/SapphireKit/Sources/SkyLightBridge/"
let nowPlayingKit = "Packages/SapphireKit/Sources/NowPlayingKit/"
let widgets = "Packages/SapphireKit/Sources/SapphireWidgets/"
let surfaces = "Sapphire/Surfaces/"
let editor = "Sapphire/Editor/"
let settings = "Sapphire/Settings/"

/// Packages Sapphire may depend on, matched against the package's URL or name. AGENTS.md: ask before adding one.
let allowedPackages: [String] = []

/// A pattern that may only appear in some places, checked line by line. Lines that are only a comment are skipped.
struct Rule {
    let message: String
    let pattern: String
    /// Where the rule is checked: path prefixes from the repository root.
    var checkedIn: [String] = [""]
    /// Where the pattern is allowed after all.
    var allowedIn: [String] = []
    /// For matches that are fine in context: given the file's lines and the match's index.
    var isFine: (([String], Int) -> Bool)? = nil
}

let rules: [Rule] = [
    Rule(message: "Private SkyLight calls stay in SkyLightBridge, looked up at runtime, so a macOS update that removes one can't crash Sapphire.",
         pattern: #"\bSLS[A-Z]\w*|SkyLight\.framework|\bCGS[A-Z]\w*\s*\("#,
         allowedIn: [skyLightBridge]),
    Rule(message: "MediaRemote stays in NowPlayingKit.",
         pattern: #"MediaRemote\.framework|\bMRMediaRemote\w*"#,
         allowedIn: [nowPlayingKit]),
    Rule(message: "Code is loaded at runtime only in SkyLightBridge, the one place that has to.",
         pattern: #"\b(dlopen|dlsym)\s*\("#,
         allowedIn: [skyLightBridge]),
    Rule(message: "Never link or load MediaRemoteAdapter.framework in the app: it's only embedded, for /usr/bin/perl to load, and it exits the process that loads it if MediaRemote is unavailable.",
         pattern: #"\bimport\s+MediaRemoteAdapter\b|\bloadAndReturnError\b|Bundle\([^)]*\)\.load\(\)"#),
    Rule(message: "Widgets can be on the lock screen, where a dialog, or a window taking focus, gets in the way of unlocking. Ask from the editor instead.",
         pattern: #"\bNSAlert\b|\.alert\(|\brunModal\b|\.sheet\(|\.confirmationDialog\(|\.popover\(|\bNSPopover\b|\.file(Importer|Exporter)\(|\bNS(Open|Save)Panel\b|\bmakeKeyAndOrderFront\b|\bNSApp(lication\.shared)?\.activate\b|\.activate\(ignoringOtherApps"#,
         checkedIn: [surfaces, widgets]),
    // The island's own panel takes the keyboard only while a note is written on it, and the island is never on the
    // lock screen (checked below).
    Rule(message: "Lock screen and desktop windows are WidgetPanels, which never become key, so the password field keeps the keyboard.",
         pattern: #":\s*(NSWindow|NSPanel)\b|\b(NSWindow|NSPanel)\("#,
         checkedIn: [surfaces],
         allowedIn: [surfaces + "WidgetPanel.swift", surfaces + "IslandPanel.swift"]),
    Rule(message: "Permission prompts go in a service's requestAccess(), which only the editor and Settings call, never a widget that may be on the lock screen.",
         pattern: #"\brequest(FullAccessTo\w+|WriteOnlyAccessTo\w+|Access\((to|for):|Authorization|WhenInUseAuthorization|AlwaysAuthorization)\b"#,
         isFine: { lines, index in
             let function = lines[...index].last { $0.contains("func ") }
             return function?.contains("func requestAccess") ?? false
         }),
    Rule(message: "Only the editor and Settings ask for permissions: a widget may be on the lock screen, where no prompt may appear.",
         pattern: #"\.requestAccess\(\)"#,
         allowedIn: [editor, settings]),
    Rule(message: "Explain why it's safe in a comment, on the line or just above it (AGENTS.md), or use a type the compiler can check.",
         pattern: #"@unchecked\s+Sendable|nonisolated\(unsafe\)"#,
         isFine: { lines, index in
             lines[max(0, index - 3)...index].contains { $0.contains("//") }
         }),
]

struct Problem {
    let path: String
    let line: Int?
    let message: String
}

func run(_ arguments: String...) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    try! process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

let root = run("git", "rev-parse", "--show-toplevel").trimmingCharacters(in: .whitespacesAndNewlines)
FileManager.default.changeCurrentDirectoryPath(root)

func read(_ path: String) -> [String] {
    ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").components(separatedBy: "\n")
}

func starts(_ path: String, withAnyOf prefixes: [String]) -> Bool {
    prefixes.contains { path.hasPrefix($0) }
}

var problems: [Problem] = []

// Tracked files and new ones not ignored, so a file is checked before it's committed. Vendor holds upstream code.
let swiftFiles = run("git", "ls-files", "--cached", "--others", "--exclude-standard", "*.swift")
    .split(separator: "\n").map(String.init)
    .filter { !$0.hasPrefix("Vendor/") && FileManager.default.fileExists(atPath: $0) }

// Simple word boundaries: by default `\b` follows Unicode, which reads `store.requestAccess` as one word.
let compiled = rules.map { (rule: $0, regex: try! Regex($0.pattern).wordBoundaryKind(.simple)) }
for path in swiftFiles {
    let lines = read(path)
    for (rule, regex) in compiled where starts(path, withAnyOf: rule.checkedIn) && !starts(path, withAnyOf: rule.allowedIn) {
        for (index, line) in lines.enumerated() {
            let code = line.trimmingCharacters(in: .whitespaces)
            if code.hasPrefix("//") || code.hasPrefix("*") || code.hasPrefix("/*") { continue }
            guard line.contains(regex), !(rule.isFine?(lines, index) ?? false) else { continue }
            problems.append(Problem(path: path, line: index + 1, message: rule.message))
        }
    }
}

// Debug-only tools are compiled out of Release.
for path in swiftFiles where path.hasPrefix("Sapphire/Developer/") {
    let code = read(path).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    if code.first != "#if DEBUG" || code.last != "#endif" {
        problems.append(Problem(path: path, line: nil, message: "Developer tools are debug-only: wrap the whole file in #if DEBUG … #endif."))
    }
}

// The windows widgets are shown in can never take the keyboard from the password field.
let panelPath = surfaces + "WidgetPanel.swift"
let panel = read(panelPath).joined(separator: "\n")
for required in [".nonactivatingPanel", "override var canBecomeKey: Bool { false }", "override var canBecomeMain: Bool { false }"]
where !panel.contains(required) {
    problems.append(Problem(path: panelPath, line: nil, message: "WidgetPanel must keep `\(required)`: lock screen windows never become key."))
}

// The island's window never activates Sapphire, and takes the keyboard only when its host lets it, while a note is
// written on it. The host ends that, and hides the island, while the Mac is locked.
let islandPanelPath = surfaces + "IslandPanel.swift"
let islandPanel = read(islandPanelPath).joined(separator: "\n")
for required in [".nonactivatingPanel", "override var canBecomeKey: Bool { takesKeyboard }", "override var canBecomeMain: Bool { false }"]
where !islandPanel.contains(required) {
    problems.append(Problem(path: islandPanelPath, line: nil, message: "IslandPanel must keep `\(required)`: it takes the keyboard only while a note is written."))
}
let islandHost = read(surfaces + "IslandHost.swift").joined(separator: "\n")
if !islandHost.contains("if isWritingNote, !canShowIslands { saveNote() }") || !islandHost.contains("!lockState.isLocked && lockState.isScreenVisible") {
    problems.append(Problem(path: surfaces + "IslandHost.swift", line: nil, message: "IslandHost must end writing a note, and hide the island, while the Mac is locked."))
}

// The adapter framework is embedded in the app, never linked to it.
let projectPath = "Sapphire.xcodeproj/project.pbxproj"
let project = read(projectPath).joined(separator: "\n")
if let start = project.range(of: "/* Begin PBXFrameworksBuildPhase section */"),
   let end = project.range(of: "/* End PBXFrameworksBuildPhase section */", range: start.upperBound..<project.endIndex),
   project[start.upperBound..<end.lowerBound].contains("MediaRemoteAdapter") {
    problems.append(Problem(path: projectPath, line: nil, message: "MediaRemoteAdapter.framework is linked to a target. It may only be embedded (Embed Frameworks), for /usr/bin/perl to load."))
}

// No dependency without asking first.
func captures(of pattern: String, in text: String) -> Set<String> {
    Set(text.matches(of: try! Regex(pattern)).compactMap { $0.output[1].substring.map(String.init) })
}
let packagePath = "Packages/SapphireKit/Package.swift"
let dependencies = [
    (projectPath, captures(of: #"XCRemoteSwiftPackageReference "([^"]+)""#, in: project)),
    (packagePath, captures(of: #"\.package\([^)]*?(?:url|path):\s*"([^"]+)""#, in: read(packagePath).joined(separator: "\n"))),
]
for (path, names) in dependencies {
    for name in names.sorted() where !allowedPackages.contains(where: { name.localizedCaseInsensitiveContains($0) }) {
        problems.append(Problem(path: path, line: nil, message: "\(name) isn't an agreed dependency. Ask before adding one (AGENTS.md); once agreed, add it to allowedPackages in scripts/check-rules.swift."))
    }
}

let inGitHubActions = ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
for problem in problems {
    if inGitHubActions {
        print("::error file=\(problem.path)\(problem.line.map { ",line=\($0)" } ?? "")::\(problem.message)")
    } else {
        print("\(problem.path):\(problem.line.map { "\($0):" } ?? "") error: \(problem.message)")
    }
}
print(problems.isEmpty
      ? "Project rules: no problems in \(swiftFiles.count) Swift files and the project."
      : "Project rules: \(problems.count) problem\(problems.count == 1 ? "" : "s").")
exit(problems.isEmpty ? 0 : 1)
