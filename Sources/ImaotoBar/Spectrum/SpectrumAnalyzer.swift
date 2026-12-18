import Accelerate
import CoreAudio

// Confined to the device's serial IO queue. Copy into an existing snapshot
// on the reader's request so the callback never allocates or waits on a lock.
final class SpectrumRing: @unchecked Sendable {
    static let count = 1024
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

final class SpectrumAnalyzer {
    private static let n = SpectrumRing.count
    private let setup: vDSP_DFT_Setup
    private let zero = [Float](repeating: 0, count: n)
    private var window = [Float](repeating: 0, count: n)
    private var input = [Float](repeating: 0, count: n)
    private var real = [Float](repeating: 0, count: n)
    private var imaginary = [Float](repeating: 0, count: n)
    private let edges: [Int]

    init?(rate: Double) {
        guard rate.isFinite, rate >= 8000,
              let setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(Self.n), .FORWARD) else { return nil }
        self.setup = setup
        edges = [1] + [180.0, 550, 1650, 5600].map {
            min(Self.n / 2, max(1, Int(ceil($0 * Double(Self.n) / rate))))
        } + [Self.n / 2]
        vDSP_hann_window(&window, vDSP_Length(Self.n), Int32(vDSP_HANN_NORM))
    }

    deinit { vDSP_DFT_DestroySetup(setup) }

    func levels(left: [Float], right: [Float]) -> [CGFloat] {
        var peaks = [Float](repeating: 0, count: 5)
        for samples in [left, right] {
            vDSP_vmul(samples, 1, window, 1, &input, 1, vDSP_Length(Self.n))
            vDSP_DFT_Execute(setup, input, zero, &real, &imaginary)
            for band in peaks.indices {
                for i in edges[band]..<edges[band + 1] {
                    peaks[band] = max(peaks[band], real[i] * real[i] + imaginary[i] * imaginary[i])
                }
            }
        }
        return peaks.map {
            let amplitude = sqrt($0) / Float(Self.n / 2)
            return CGFloat(min(1, max(0, (20 * log10(max(amplitude, 1e-8)) + 70) / 64)))
        }
    }
}
