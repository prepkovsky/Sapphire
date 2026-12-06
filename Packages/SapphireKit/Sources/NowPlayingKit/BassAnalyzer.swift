import Accelerate

/// How loud each part of the low end is, from 0 (nothing) to 1 (as loud as bass gets in a loud mix).
public struct BassFrame: Equatable, Sendable {
    public var levels: [Float]
    /// Whether anything but digital silence came in since the last frame. A tap macOS doesn't allow hears only that.
    public var heardSound: Bool

    public init(levels: [Float], heardSound: Bool) {
        self.levels = levels
        self.heardSound = heardSound
    }
}

/// Turns sound into a few bands of bass, 30 to 250 Hz, about 30 times a second. Bars rise as fast as the sound and
/// fall back more slowly, like a hi-fi's meter, so a kick drum stays visible for a moment. They're measured against
/// the loudest bass of the last few seconds, so a quiet video moves them as much as a loud record.
///
/// It isn't thread safe: give it samples from one queue at a time. Nothing it does allocates once it's made, so it
/// can keep up with an audio callback.
public final class BassAnalyzer {
    /// Where the bands start and end, in Hz, spaced evenly in pitch.
    public static let bandEdges: [Double] = [30, 43, 61, 87, 123, 176, 250]
    public static var bandCount: Int { bandEdges.count - 1 }

    /// 4096 samples tell apart about 11 Hz, enough to split the low end into bands; at 48 kHz that's 85 ms of sound.
    static let fftSize = 4096
    /// A bar is full at the loudest bass of late, and empty this many dB below it.
    static let range: Float = 36
    /// The quietest that counts as the loudest of late, in dB of a full-scale sine, so near-silence doesn't fill the bars.
    static let quietestPeak: Float = -30
    /// How fast the loudest of late is forgotten, in dB a second.
    static let peakFallPerSecond: Float = 3
    /// How far a bar falls each second once the sound gets quieter, in bar heights.
    static let fallPerSecond: Float = 2.4

    public let sampleRate: Double
    public private(set) var levels: [Float]

    private let hop: Int
    private let bandBins: [ClosedRange<Int>]
    private let fallPerUpdate: Float
    private let peakFallPerUpdate: Float
    /// The loudest any band has been lately, in dB.
    private var recentPeak = BassAnalyzer.quietestPeak
    private let fft: vDSP.FFT<DSPSplitComplex>
    private let window: [Float]
    /// The last `fftSize` samples, as a ring that `position` goes round.
    private var history: [Float]
    private var position = 0
    private var sinceUpdate = 0
    private var heardSound = false
    private var frame: [Float]
    private var real: [Float]
    private var imaginary: [Float]
    private var bandDecibels: [Float]

    public init(sampleRate: Double, updatesPerSecond: Double = 30) {
        let size = Self.fftSize
        self.sampleRate = sampleRate
        hop = max(1, Int(sampleRate / updatesPerSecond))
        fallPerUpdate = Self.fallPerSecond / Float(updatesPerSecond)
        peakFallPerUpdate = Self.peakFallPerSecond / Float(updatesPerSecond)
        bandBins = Self.bins(for: Self.bandEdges, sampleRate: sampleRate, size: size)
        fft = vDSP.FFT(log2n: vDSP_Length(log2(Double(size))), radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
        history = Array(repeating: 0, count: size)
        frame = Array(repeating: 0, count: size)
        real = Array(repeating: 0, count: size / 2)
        imaginary = Array(repeating: 0, count: size / 2)
        levels = Array(repeating: 0, count: Self.bandCount)
        bandDecibels = Array(repeating: -.infinity, count: Self.bandCount)
    }

    /// Adds samples, interleaved when there's more than one channel, which are mixed down to one. Returns the levels
    /// each time enough has come in for another update: at most one frame, however much is added at once.
    public func add(_ samples: UnsafeBufferPointer<Float>, channels: Int = 1) -> BassFrame? {
        let channels = max(channels, 1)
        let frames = samples.count / channels
        var updated = false
        for index in 0..<frames {
            var sample: Float = 0
            for channel in 0..<channels { sample += samples[index * channels + channel] }
            sample /= Float(channels)
            if sample != 0 { heardSound = true }
            history[position] = sample
            position = (position + 1) % history.count
            sinceUpdate += 1
            if sinceUpdate >= hop {
                sinceUpdate = 0
                analyze()
                updated = true
            }
        }
        guard updated else { return nil }
        defer { heardSound = false }
        return BassFrame(levels: levels, heardSound: heardSound)
    }

    /// The loudest frequency in each band, in dB of a full-scale sine, mapped onto a bar below the loudest of late.
    private func analyze() {
        let size = history.count
        // Oldest sample first, so the window lines up with the sound.
        let tail = size - position
        frame.withUnsafeMutableBufferPointer { frame in
            history.withUnsafeBufferPointer { history in
                frame.baseAddress!.update(from: history.baseAddress! + position, count: tail)
                (frame.baseAddress! + tail).update(from: history.baseAddress!, count: position)
            }
            vDSP_vmul(frame.baseAddress!, 1, window, 1, frame.baseAddress!, 1, vDSP_Length(size))
        }
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                frame.withUnsafeBytes { bytes in
                    vDSP_ctoz(bytes.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(size / 2))
                }
                fft.forward(input: split, output: &split)
            }
        }
        var loudest = -Float.infinity
        for (band, bins) in bandBins.enumerated() {
            var peak: Float = 0
            for bin in bins {
                peak = max(peak, (real[bin] * real[bin] + imaginary[bin] * imaginary[bin]).squareRoot())
            }
            // A Hann-windowed sine of amplitude 1 comes out of the transform at `size / 2`.
            let decibels = Self.decibels(ofAmplitude: peak * 2 / Float(size))
            bandDecibels[band] = decibels
            loudest = max(loudest, decibels)
        }
        recentPeak = max(loudest, recentPeak - peakFallPerUpdate, Self.quietestPeak)
        for band in levels.indices {
            let target = min(max((bandDecibels[band] - (recentPeak - Self.range)) / Self.range, 0), 1)
            levels[band] = max(target, levels[band] - fallPerUpdate)
        }
    }

    static func decibels(ofAmplitude amplitude: Float) -> Float {
        amplitude > 0 ? 20 * log10(amplitude) : -.infinity
    }

    /// The bins each band reads, at least one each, so the lowest bands still show with coarse bins.
    static func bins(for edges: [Double], sampleRate: Double, size: Int) -> [ClosedRange<Int>] {
        let binWidth = sampleRate / Double(size)
        return zip(edges, edges.dropFirst()).map { low, high in
            let first = Int((low / binWidth).rounded(.up))
            let last = Int((high / binWidth).rounded(.up)) - 1
            if first <= last { return max(first, 1)...max(last, 1) }
            let nearest = max(Int(((low + high) / 2 / binWidth).rounded()), 1)
            return nearest...nearest
        }
    }
}
