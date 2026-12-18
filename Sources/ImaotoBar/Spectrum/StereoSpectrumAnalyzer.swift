import Foundation
import CoreAudio

// Confined to the device's serial IO queue. Copy into an existing snapshot
// on the reader's request so the callback never allocates or waits on a lock.
final class SpectrumRing: @unchecked Sendable {
    static let count = 2048
    private var left = [Float](repeating: 0, count: count)
    private var right = [Float](repeating: 0, count: count)
    private var head = 0
    private var available = 0
    private var fresh = false

    func append(_ input: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = buffers.first, let data = first.mData else { return }
        let channels = max(1, Int(first.mNumberChannels))
        let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size / channels
        let l = data.assumingMemoryBound(to: Float.self)
        var r = channels > 1 ? l + 1 : l
        if channels == 1, buffers.count > 1, buffers[1].mDataByteSize >= first.mDataByteSize,
           let other = buffers[1].mData {
            r = other.assumingMemoryBound(to: Float.self)
        }
        for frame in 0..<frames {
            let i = frame * channels
            left[head] = l[i].isFinite ? l[i] : 0
            right[head] = r[i].isFinite ? r[i] : 0
            head = (head + 1) % Self.count
        }
        available = min(Self.count, available + frames)
        fresh = fresh || frames > 0
    }

    func read(left outputL: inout [Float], right outputR: inout [Float]) -> Bool {
        guard fresh, available == Self.count else { return false }
        fresh = false
        for i in 0..<Self.count {
            let offset = (head + i) % Self.count
            outputL[i] = left[offset]
            outputR[i] = right[offset]
        }
        return true
    }
}

// Analyze channels separately so out-of-phase stereo never cancels in a mono mix.
final class StereoSpectrumAnalyzer {
    private let leftAnalyzer: SpectrumAnalyzer
    private let rightAnalyzer: SpectrumAnalyzer

    init?(rate: Double) {
        guard rate.isFinite, rate >= 8000 else { return nil }
        leftAnalyzer = SpectrumAnalyzer(sampleRate: rate)
        rightAnalyzer = SpectrumAnalyzer(sampleRate: rate)
    }

    func levels(left: [Float], right: [Float], dt: Double) -> [CGFloat] {
        leftAnalyzer.pushSamples(left)
        rightAnalyzer.pushSamples(right)
        let l = leftAnalyzer.step(dt: dt)
        let r = rightAnalyzer.step(dt: dt)
        // Fold the two bass bands (20–81 and 81–170 Hz) into the first of five bars.
        let bands = zip(l, r).map { CGFloat(max($0, $1)) }
        return [max(bands[0], bands[1]), bands[2], bands[3], bands[4], bands[5]]
    }
}
