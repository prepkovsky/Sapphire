import Foundation
import Testing
@testable import NowPlayingKit

/// Runs the real check, through `/usr/bin/perl`, against a stand-in for the adapter's script that exits as told.
struct AdapterCheckTests {
    private struct Run {
        var result: SourceCheck
        var arguments: [String]
        var framework: String
    }

    private func check(exitingWith status: Int32, message: String = "", sleeping seconds: Int = 0, hasTestClient: Bool = true,
                       timeLimit: Duration = .seconds(10)) async throws -> Run {
        let folder = FileManager.default.temporaryDirectory.appending(path: "AdapterCheck-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let framework = folder.appending(path: "Fake.framework")
        let resources = framework.appending(path: "Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let argumentsFile = folder.appending(path: "arguments")
        let script = """
            open(my $file, '>', '\(argumentsFile.path(percentEncoded: false))'); print $file join("\\n", @ARGV); close($file);
            sleep \(seconds);
            print STDERR "\(message)\\n" if length "\(message)";
            exit \(status);
            """
        try script.write(to: resources.appending(path: "mediaremote-adapter.pl"), atomically: true, encoding: .utf8)
        let source = MediaRemoteAdapterSource(frameworkURL: framework,
                                              testClientURL: hasTestClient ? URL(filePath: "/Applications/Sapphire.app/Contents/Helpers/TestClient") : nil,
                                              checkTimeLimit: timeLimit)
        let result = await source.check()
        let arguments = (try? String(contentsOf: argumentsFile, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        return Run(result: result, arguments: arguments, framework: framework.path(percentEncoded: false))
    }

    private func isBroken(_ result: SourceCheck) -> Bool {
        if case .broken = result { true } else { false }
    }

    private func isInconclusive(_ result: SourceCheck) -> Bool {
        if case .inconclusive = result { true } else { false }
    }

    @Test func passesTheTestClientToTheAdaptersTest() async throws {
        let run = try await check(exitingWith: 0)
        #expect(run.result == .works)
        #expect(run.arguments == [run.framework, "/Applications/Sapphire.app/Contents/Helpers/TestClient", "test"])
    }

    @Test func mediaRemoteNotAnsweringIsBroken() async throws {
        let run = try await check(exitingWith: 4, message: "No data")
        #expect(run.result == .broken("The adapter's test failed (exit status 4: No data)"))
    }

    @Test func anAdapterThatDoesntLoadIsBroken() async throws {
        let run = try await check(exitingWith: 1, message: "Failed to load framework")
        #expect(isBroken(run.result), "\(run.result)")
    }

    @Test func aTestClientThatDoesntRunCantTell() async throws {
        for status: Int32 in [2, 3] {
            let run = try await check(exitingWith: status)
            #expect(isInconclusive(run.result), "\(status): \(run.result)")
        }
    }

    @Test func withoutTheTestClientNothingPlayingCantTell() async throws {
        let run = try await check(exitingWith: 1, message: "Test client path is missing", hasTestClient: false)
        #expect(isInconclusive(run.result), "\(run.result)")
        #expect(run.arguments == [run.framework, "test"])
    }

    @Test func aTestThatTakesTooLongIsStopped() async throws {
        let clock = ContinuousClock()
        let start = clock.now
        let run = try await check(exitingWith: 0, sleeping: 5, timeLimit: .milliseconds(500))
        #expect(isInconclusive(run.result), "\(run.result)")
        // Not waited out: the adapter was stopped.
        #expect(clock.now - start < .seconds(3))
    }
}
