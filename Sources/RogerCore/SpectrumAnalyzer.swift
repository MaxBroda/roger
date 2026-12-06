import AVFAudio
import Accelerate
import Foundation

/// Splits audio into fixed frequency bands, fundamentals left, sibilants right.
public final class SpectrumAnalyzer {
    /// Below is rumble, above it speech carries too little energy.
    private static let lowestFrequencyHz: Float = 90
    private static let highestFrequencyHz: Float = 7_000

    private static let floorDecibels: Float = -78
    private static let ceilingDecibels: Float = -24
    /// Below 1 lifts quiet bands without clipping the loud ones.
    private static let curve: Float = 0.62

    /// About 290 ms to fall to a third: at four to seven syllables a second, a
    /// faster fall reads as fast-forwarded, a slower one as sluggish.
    private static let decay: Float = 0.88
    /// Not zero because a headset mic rides its own gain and spikes would snap the
    /// bar to full height; nine tenths of a step still arrive within about 130 ms.
    private static let attack: Float = 0.55

    /// Fixed because chunk sizes differ per device (10 ms built-in, 20 ms Bluetooth)
    /// and the bars would otherwise move at the device's pace.
    private static let framesPerSecond: Double = 30

    private let fftSize: Int
    private let fft: vDSP.FFT<DSPSplitComplex>
    private let window: [Float]
    private let bandBins: [Range<Int>]
    private let hopSize: Int

    private var levels: [Float]
    private var samples: [Float]
    /// The last `fftSize` samples, oldest at ``ringIndex``. A full window every time:
    /// a chunk padded with silence lands in the Hann window's flank and reads as a whisper.
    private var ring: [Float]
    private var ringIndex = 0
    private var samplesSinceAnalysis = 0

    public var bandCount: Int { bandBins.count }

    /// - Returns: `nil` if `bandCount` is not positive or `fftSize` not a power of two.
    public init?(bandCount: Int, sampleRate: Double, fftSize: Int = 1024) {
        guard bandCount > 0, fftSize > 0, fftSize & (fftSize - 1) == 0 else { return nil }
        let log2n = vDSP_Length(log2(Double(fftSize)))
        guard let fft = vDSP.FFT(log2n: log2n, radix: .radix2, ofType: DSPSplitComplex.self) else {
            return nil
        }

        self.fftSize = fftSize
        self.fft = fft
        self.window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized,
                                  count: fftSize, isHalfWindow: false)
        self.bandBins = Self.bandBins(count: bandCount, sampleRate: sampleRate, fftSize: fftSize)
        self.hopSize = max(1, Int(sampleRate / Self.framesPerSecond))
        self.levels = Array(repeating: 0, count: bandCount)
        self.samples = Array(repeating: 0, count: fftSize)
        self.ring = Array(repeating: 0, count: fftSize)
    }

    /// One level in 0…1 per band. Levels move only once ``hopSize`` fresh samples arrived.
    public func analyze(_ chunk: AudioChunk) -> [Float] {
        guard append(from: chunk.buffer) else { return levels }
        guard samplesSinceAnalysis >= hopSize else { return levels }
        // Keep the remainder: chunks are no multiple of the hop, and dropping it
        // would snap the rate to the chunk grid (every 40 ms instead of 33 ms).
        samplesSinceAnalysis %= hopSize
        unrollRing()

        var windowed = [Float](repeating: 0, count: fftSize)
        vDSP.multiply(samples, window, result: &windowed)

        let magnitudes = magnitudes(of: windowed)

        for (index, bins) in bandBins.enumerated() {
            // Peak rather than mean: a strong partial should drive the bar, not be
            // diluted by silent neighbouring bins.
            let peak = bins.isEmpty ? 0 : magnitudes[bins].max() ?? 0
            let decibels = 20 * log10(max(peak, 1e-9))
            let span = Self.ceilingDecibels - Self.floorDecibels
            let normalized = min(max((decibels - Self.floorDecibels) / span, 0), 1)
            let target = pow(normalized, Self.curve)

            let inertia = target > levels[index] ? Self.attack : Self.decay
            levels[index] = levels[index] * inertia + target * (1 - inertia)
        }

        return levels
    }

    /// Both sample formats: the Speech framework prefers float or int16 depending on the model.
    private func append(from buffer: AVAudioPCMBuffer) -> Bool {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return false }

        // Of more than one window in a chunk, only the tail is still audible when drawn.
        let used = min(frames, fftSize)
        let offset = frames - used

        if let channel = buffer.floatChannelData?[0] {
            for index in 0..<used {
                ring[ringIndex] = channel[offset + index]
                ringIndex = (ringIndex + 1) % fftSize
            }
        } else if let channel = buffer.int16ChannelData?[0] {
            let fullScale = Float(Int16.max)
            for index in 0..<used {
                ring[ringIndex] = Float(channel[offset + index]) / fullScale
                ringIndex = (ringIndex + 1) % fftSize
            }
        } else {
            return false
        }

        samplesSinceAnalysis += used
        return true
    }

    /// Into ``samples``, oldest first.
    private func unrollRing() {
        let head = fftSize - ringIndex
        for index in 0..<head { samples[index] = ring[ringIndex + index] }
        for index in 0..<ringIndex { samples[head + index] = ring[index] }
    }

    private func magnitudes(of input: [Float]) -> [Float] {
        let half = fftSize / 2
        var realIn = input
        var imagIn = [Float](repeating: 0, count: fftSize)
        var realOut = [Float](repeating: 0, count: fftSize)
        var imagOut = [Float](repeating: 0, count: fftSize)
        var result = [Float](repeating: 0, count: half)

        realIn.withUnsafeMutableBufferPointer { realInPtr in
            imagIn.withUnsafeMutableBufferPointer { imagInPtr in
                realOut.withUnsafeMutableBufferPointer { realOutPtr in
                    imagOut.withUnsafeMutableBufferPointer { imagOutPtr in
                        let input = DSPSplitComplex(
                            realp: realInPtr.baseAddress!,
                            imagp: imagInPtr.baseAddress!
                        )
                        var output = DSPSplitComplex(
                            realp: realOutPtr.baseAddress!,
                            imagp: imagOutPtr.baseAddress!
                        )
                        fft.forward(input: input, output: &output)

                        // Only the lower half carries information — above it the
                        // spectrum of a real signal mirrors.
                        let lower = DSPSplitComplex(
                            realp: realOutPtr.baseAddress!,
                            imagp: imagOutPtr.baseAddress!
                        )
                        vDSP.absolute(lower, result: &result)
                    }
                }
            }
        }

        // Normalise so the scale stays independent of the FFT size.
        return vDSP.divide(result, Float(fftSize))
    }

    /// Logarithmic, because hearing works in octaves — linear would waste half the
    /// display on the top frequencies.
    private static func bandBins(count: Int, sampleRate: Double, fftSize: Int) -> [Range<Int>] {
        let binWidth = Float(sampleRate) / Float(fftSize)
        let highestBin = fftSize / 2
        let ratio = highestFrequencyHz / lowestFrequencyHz

        return (0..<count).map { index in
            let lower = lowestFrequencyHz * pow(ratio, Float(index) / Float(count))
            let upper = lowestFrequencyHz * pow(ratio, Float(index + 1) / Float(count))
            let lowerBin = min(max(Int(lower / binWidth), 1), highestBin - 1)
            // At least one bin per band: at the bottom the edges sit closer than
            // the resolution, and the bars would stay silent.
            let upperBin = min(max(Int(upper / binWidth), lowerBin + 1), highestBin)
            return lowerBin..<upperBin
        }
    }
}
