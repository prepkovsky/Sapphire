import Foundation
import OSLog

/// Reads what's playing system-wide through the bundled mediaremote-adapter.
///
/// Since macOS 15.4, MediaRemote only answers Apple's own processes, so the adapter framework is loaded into
/// `/usr/bin/perl`, which streams JSON back. Never load the framework into Sapphire itself: it runs setup code
/// when it loads and exits its process if MediaRemote is unavailable.
public final class MediaRemoteAdapterSource: NowPlayingSource {
    public let frameworkURL: URL
    /// The adapter's test client, which `check()` needs when nothing is playing.
    public let testClientURL: URL?
    /// How long the adapter's test may take: it waits up to 3 s for the test client, and as long again for it to go.
    let checkTimeLimit: Duration
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "MediaRemoteAdapter")
    /// Every adapter process this source has started that hasn't finished yet.
    private let running = OSAllocatedUnfairLock(initialState: [Process]())

    public convenience init(frameworkURL: URL, testClientURL: URL? = nil) {
        self.init(frameworkURL: frameworkURL, testClientURL: testClientURL, checkTimeLimit: .seconds(20))
    }

    init(frameworkURL: URL, testClientURL: URL?, checkTimeLimit: Duration) {
        self.frameworkURL = frameworkURL
        self.testClientURL = testClientURL
        self.checkTimeLimit = checkTimeLimit
    }

    /// The adapter embedded in the app, or `nil` if it's missing, with its test client from `Contents/Helpers`.
    public convenience init?(bundle: Bundle = .main) {
        guard let url = bundle.privateFrameworksURL?.appending(path: "MediaRemoteAdapter.framework"),
              FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
        else { return nil }
        let testClient = bundle.bundleURL.appending(path: "Contents/Helpers/MediaRemoteAdapterTestClient")
        self.init(frameworkURL: url,
                  testClientURL: FileManager.default.isExecutableFile(atPath: testClient.path(percentEncoded: false)) ? testClient : nil)
    }

    /// Each subscriber gets its own adapter process, which stops when the subscriber cancels.
    /// The stream finishes if the adapter exits, for example because a macOS update blocked it.
    public var updates: AsyncStream<NowPlayingSnapshot?> {
        AsyncStream { continuation in
            let task = Task { await self.stream(into: continuation) }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func send(_ command: PlaybackCommand) async throws {
        try await runToCompletion(["send", String(command.mediaRemoteID)])
    }

    public func seek(to position: TimeInterval) async throws {
        try await runToCompletion(["seek", String(Int(max(0, position) * 1_000_000))])
    }

    /// Runs the adapter's own test. With something playing or paused it only asks MediaRemote. With nothing, it
    /// starts the test client, which poses as a player for a moment so there's something to read; the adapter
    /// leaves the client out of everything else it reports, so widgets never show it.
    public func check() async -> SourceCheck {
        let arguments = (testClientURL.map { [$0.path(percentEncoded: false)] } ?? []) + ["test"]
        let finished: (status: Int32, message: String)?
        do {
            finished = try await withThrowingTaskGroup(of: (status: Int32, message: String)?.self) { group in
                group.addTask {
                    let errors = Pipe()
                    let status = try await self.run(arguments, output: nil, errors: errors)
                    // It prints at most a line, so reading after it's finished can't block on a full pipe.
                    let data = (try? errors.fileHandleForReading.readToEnd()) ?? Data()
                    return (status, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
                }
                group.addTask {
                    try await Task.sleep(for: self.checkTimeLimit)
                    return nil
                }
                // The first to finish; cancelling the other stops the adapter if it's still going.
                let first = try await group.next() ?? nil
                group.cancelAll()
                return first
            }
        } catch {
            return .broken("Couldn't start the adapter: \(error)")
        }
        guard let (status, message) = finished else { return .inconclusive("The test took over \(checkTimeLimit)") }
        let detail = "exit status \(status)\(message.isEmpty ? "" : ": \(message)")"
        switch status {
        case 0:
            return .works
        // 2 and 3: the test client didn't start or didn't get ready. 1 without a client: nothing was playing, and
        // the test needs the client to tell. Either way, no answer about MediaRemote.
        case 2, 3:
            return .inconclusive("The test client didn't run (\(detail))")
        case 1 where testClientURL == nil:
            return .inconclusive("Nothing is playing and the test client is missing (\(detail))")
        // 4: MediaRemote didn't answer even with the test client playing. Others: the adapter didn't load.
        default:
            return .broken("The adapter's test failed (\(detail))")
        }
    }

    /// The adapters running now, for measuring what they cost.
    public var processIdentifiers: [Int32] {
        running.withLock { processes in processes.filter(\.isRunning).map(\.processIdentifier) }
    }

    /// Stops every adapter this source started, right away. For when Sapphire quits: there's no time left for tasks
    /// to notice they were cancelled, and an adapter left behind keeps running on its own.
    public func terminateRunningProcesses() {
        for process in running.withLock({ $0 }) where process.isRunning {
            process.terminate()
        }
    }

    private var scriptURL: URL {
        frameworkURL.appending(path: "Resources/mediaremote-adapter.pl")
    }

    private func stream(into continuation: AsyncStream<NowPlayingSnapshot?>.Continuation) async {
        let output = Pipe()
        let errors = Pipe()
        async let status = run(["stream", "--micros", "--debounce=100"], output: output, errors: errors)
        async let errorLog: Void = logErrors(from: errors)

        var lines = LineBuffer()
        var state = AdapterState()
        var previous: NowPlayingSnapshot?
        var hasYielded = false
        var loggedSummary = ""
        for await chunk in output.fileHandleForReading.chunks {
            for line in lines.append(chunk) {
                do {
                    try state.apply(line)
                } catch {
                    log.error("Skipped an adapter line: \(String(describing: error), privacy: .public)")
                    continue
                }
                let snapshot = state.snapshot(receivedAt: .now)
                let summary = snapshot.map { "\($0.sourceBundleID ?? "Unknown app") reports \(state.summary)" } ?? "Nothing playing"
                if summary != loggedSummary {
                    log.notice("\(summary, privacy: .public)")
                    loggedSummary = summary
                }
                guard !hasYielded || snapshot != previous else { continue }
                continuation.yield(snapshot)
                previous = snapshot
                hasYielded = true
            }
        }

        do {
            let status = try await status
            log.notice("Adapter stream ended with exit status \(status, privacy: .public)")
        } catch {
            log.error("Couldn't start the adapter: \(String(describing: error), privacy: .public)")
        }
        await errorLog
        continuation.finish()
    }

    private func runToCompletion(_ arguments: [String]) async throws {
        let errors = Pipe()
        let status = try await run(arguments, output: nil, errors: errors)
        guard status == 0 else {
            // `send` and `seek` print at most a line, so reading after exit can't block on a full pipe.
            let data = (try? errors.fileHandleForReading.readToEnd()) ?? Data()
            let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            log.error("Adapter \(arguments.joined(separator: " "), privacy: .public) failed (\(status, privacy: .public)): \(message, privacy: .public)")
            throw MediaRemoteAdapterError.commandFailed(status: status, message: message)
        }
    }

    /// Runs the adapter script and returns its exit status. Cancelling the task stops the process.
    private func run(_ arguments: [String], output: Pipe?, errors: Pipe) async throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/perl")
        process.arguments = [scriptURL.path(percentEncoded: false), frameworkURL.path(percentEncoded: false)] + arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output ?? FileHandle.nullDevice
        process.standardError = errors
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { [running] finished in
                    running.withLock { $0.removeAll { $0 === finished } }
                    continuation.resume(returning: finished.terminationStatus)
                }
                running.withLock { $0.append(process) }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    running.withLock { $0.removeAll { $0 === process } }
                    // Nothing will ever write to the pipes, so close them or their readers would wait forever.
                    try? output?.fileHandleForWriting.close()
                    try? errors.fileHandleForWriting.close()
                    continuation.resume(throwing: error)
                    return
                }
                if Task.isCancelled { process.terminate() }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    private func logErrors(from pipe: Pipe) async {
        var lines = LineBuffer()
        for await chunk in pipe.fileHandleForReading.chunks {
            for line in lines.append(chunk) {
                log.error("Adapter: \(String(decoding: line, as: UTF8.self), privacy: .public)")
            }
        }
    }
}

public enum MediaRemoteAdapterError: Error, CustomStringConvertible {
    case commandFailed(status: Int32, message: String)

    public var description: String {
        switch self {
        case let .commandFailed(status, message):
            message.isEmpty ? "The adapter failed with exit status \(status)" : message
        }
    }
}
