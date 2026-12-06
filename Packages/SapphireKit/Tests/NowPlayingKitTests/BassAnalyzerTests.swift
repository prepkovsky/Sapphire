import Foundation
import Testing
@testable import NowPlayingKit

struct BassAnalyzerTests {
    private let sampleRate = 48_000.0

    /// `seconds` of a sine, as `channels` interleaved channels carrying the same sound.
    private func sine(_ frequency: Double, amplitude: Float, seconds: Double, channels: Int = 1) -> [Float] {
        let count = Int(sampleRate * seconds)
        return (0..<count).flatMap { index in
            let sample = amplitude * Float(sin(2 * .pi * frequency * Double(index) / sampleRate))
            return Array(repeating: sample, count: channels)
        }
    }

    /// Feeds the samples in buffers of 512, as an audio device would, and returns the last frame.
    private func feed(_ samples: [Float], to analyzer: BassAnalyzer, channels: Int = 1) -> BassFrame? {
        var last: BassFrame?
        let chunk = 512 * channels
        samples.withUnsafeBufferPointer { buffer in
            for start in stride(from: 0, to: buffer.count, by: chunk) {
                let slice = UnsafeBufferPointer(rebasing: buffer[start..<min(start + chunk, buffer.count)])
                if let frame = analyzer.add(slice, channels: channels) { last = frame }
            }
        }
        return last
    }

    private func loudestBand(_ levels: [Float]) -> Int? {
        levels.indices.max { levels[$0] < levels[$1] }
    }

    @Test func silenceLeavesEveryBarEmpty() throws {
        let analyzer = BassAnalyzer(sampleRate: sampleRate)
        let frame = try #require(feed(Array(repeating: 0, count: 48_000), to: analyzer))
        #expect(frame.levels == Array(repeating: 0, count: BassAnalyzer.bandCount))
        #expect(!frame.heardSound)
    }

    @Test(arguments: [(36.0, 0), (50.0, 1), (72.0, 2), (100.0, 3), (150.0, 4), (210.0, 5)])
    func toneLightsItsOwnBand(frequency: Double, band: Int) throws {
        let analyzer = BassAnalyzer(sampleRate: sampleRate)
        let frame = try #require(feed(sine(frequency, amplitude: 0.25, seconds: 0.5), to: analyzer))
        #expect(loudestBand(frame.levels) == band)
        #expect(frame.heardSound)
    }

    @Test func treblesLeaveTheBarsAlone() throws {
        let analyzer = BassAnalyzer(sampleRate: sampleRate)
        let frame = try #require(feed(sine(2_000, amplitude: 0.5, seconds: 0.5), to: analyzer))
        #expect(frame.levels.allSatisfy { $0 < 0.1 })
        #expect(frame.heardSound)
    }

    @Test func louderFillsMore() throws {
        let quiet = try #require(feed(sine(60, amplitude: 0.01, seconds: 0.5), to: BassAnalyzer(sampleRate: sampleRate)))
        let loud = try #require(feed(sine(60, amplitude: 0.1, seconds: 0.5), to: BassAnalyzer(sampleRate: sampleRate)))
        #expect(loud.levels[1] > quiet.levels[1] + 0.2)
    }

    /// The loudest bass of late fills its bar.
    @Test func fullScaleFillsTheBar() throws {
        let frame = try #require(feed(sine(60, amplitude: 1, seconds: 0.5), to: BassAnalyzer(sampleRate: sampleRate)))
        #expect(frame.levels[1] == 1)
    }

    @Test func quietSongsStillMoveTheBars() throws {
        let frame = try #require(feed(sine(60, amplitude: 0.01, seconds: 0.5), to: BassAnalyzer(sampleRate: sampleRate)))
        #expect(frame.levels[1] > 0.5)
    }

    @Test func nearSilenceStaysLow() throws {
        let frame = try #require(feed(sine(60, amplitude: 0.000_05, seconds: 0.5), to: BassAnalyzer(sampleRate: sampleRate)))
        #expect(frame.levels[1] < 0.1)
        #expect(frame.heardSound)
    }

    @Test func aQuieterPartAfterALoudOneShowsLower() throws {
        let analyzer = BassAnalyzer(sampleRate: sampleRate)
        _ = feed(sine(60, amplitude: 0.5, seconds: 0.5), to: analyzer)
        let quieter = try #require(feed(sine(60, amplitude: 0.05, seconds: 1), to: analyzer))
        #expect(quieter.levels[1] < 0.6)
        #expect(quieter.levels[1] > 0.2)
    }

    @Test func mixesChannelsDown() throws {
        let analyzer = BassAnalyzer(sampleRate: sampleRate)
        let frame = try #require(feed(sine(100, amplitude: 0.25, seconds: 0.5, channels: 2), to: analyzer, channels: 2))
        #expect(loudestBand(frame.levels) == 3)
    }

    @Test func barsFallSlowlyAfterTheSoundStops() throws {
        let analyzer = BassAnalyzer(sampleRate: sampleRate)
        let playing = try #require(feed(sine(60, amplitude: 0.5, seconds: 0.5), to: analyzer))
        // Long enough for the last of the tone to leave the analysis window, but not for the bar to fall all the way.
        let justAfter = try #require(feed(Array(repeating: 0, count: Int(sampleRate * 0.15)), to: analyzer))
        #expect(justAfter.levels[1] > 0)
        #expect(justAfter.levels[1] < playing.levels[1])
        let later = try #require(feed(Array(repeating: 0, count: Int(sampleRate)), to: analyzer))
        #expect(later.levels[1] == 0)
    }

    @Test func updatesAboutThirtyTimesASecond() {
        let analyzer = BassAnalyzer(sampleRate: sampleRate)
        var frames = 0
        let samples = sine(60, amplitude: 0.5, seconds: 1)
        samples.withUnsafeBufferPointer { buffer in
            for start in stride(from: 0, to: buffer.count, by: 256) {
                if analyzer.add(UnsafeBufferPointer(rebasing: buffer[start..<min(start + 256, buffer.count)])) != nil { frames += 1 }
            }
        }
        #expect((29...31).contains(frames))
    }

    @Test func everyBandReadsAtLeastOneBin() {
        for sampleRate in [44_100.0, 48_000, 96_000] {
            let bins = BassAnalyzer.bins(for: BassAnalyzer.bandEdges, sampleRate: sampleRate, size: BassAnalyzer.fftSize)
            #expect(bins.count == BassAnalyzer.bandCount)
            #expect(bins.allSatisfy { $0.lowerBound >= 1 })
        }
    }
}
