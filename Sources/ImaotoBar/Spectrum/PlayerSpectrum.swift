import CoreAudio
import Foundation

enum PlayerSpectrum {
    private enum Failure: Error { case unavailable, audio(OSStatus) }

    private static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw Failure.audio(status) }
    }

    private static func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultOutput() -> AudioObjectID? {
        var query = property(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioObjectID(kAudioObjectUnknown)
        var bytes = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &query,
                                         0, nil, &bytes, &device) == noErr else { return nil }
        return device
    }

    private static func processID(_ pid: pid_t) throws -> AudioObjectID {
        var query = property(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var target = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var bytes = UInt32(MemoryLayout<AudioObjectID>.size)
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &query,
            UInt32(MemoryLayout<pid_t>.size), &target, &bytes, &object))
        guard object != kAudioObjectUnknown else { throw Failure.unavailable }
        return object
    }

    // A single task owns the entire capture lifetime, including partial setup failures.
    static func run(pid: pid_t, publish: @MainActor ([CGFloat]) -> Void) async throws {
        try Task.checkCancellation()
        guard let process = try? processID(pid) else { throw SpectrumInterruption.processUnavailable }
        let output = defaultOutput()
        let description = CATapDescription(stereoMixdownOfProcesses: [process])
        description.name = "ImaotoBar Spectrum"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tap: AudioObjectID = 0
        try check(AudioHardwareCreateProcessTap(description, &tap))
        defer { AudioHardwareDestroyProcessTap(tap) }
        try Task.checkCancellation()

        var format = AudioStreamBasicDescription()
        var bytes = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var query = property(kAudioTapPropertyFormat)
        try check(AudioObjectGetPropertyData(tap, &query, 0, nil, &bytes, &format))
        guard format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel == 32,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              let analyzer = StereoSpectrumAnalyzer(rate: format.mSampleRate) else { throw Failure.unavailable }

        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: description.name,
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                              kAudioSubTapDriftCompensationKey: true]]
        ]
        var device: AudioObjectID = 0
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &device))
        defer { AudioHardwareDestroyAggregateDevice(device) }
        let queue = DispatchQueue(label: "ImaotoBar.Spectrum.IO", qos: .userInteractive)
        let ring = SpectrumRing()
        var proc: AudioDeviceIOProcID?
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, _, _, _ in
            ring.append(input)
        })
        guard let proc else { throw Failure.unavailable }
        defer { AudioDeviceDestroyIOProcID(device, proc) }
        try Task.checkCancellation()
        try check(AudioDeviceStart(device, proc))
        defer { AudioDeviceStop(device, proc) }

        var left = [Float](repeating: 0, count: SpectrumRing.count)
        var right = left
        var previous: [CGFloat] = []
        var lastInput = ContinuousClock.now
        var lastSignal = lastInput
        var nextCheck = lastInput + .seconds(1)
        var reportedSilence = false
        while !Task.isCancelled {
            try await Task.sleep(for: .milliseconds(40))
            let now = ContinuousClock.now
            if now >= nextCheck {
                guard output == defaultOutput() else { throw SpectrumInterruption.outputChanged }
                guard (try? processID(pid)) == process else { throw SpectrumInterruption.processUnavailable }
                nextCheck = now + .seconds(1)
            }
            let fresh = queue.sync { ring.read(left: &left, right: &right) }
            let elapsed = (now - lastInput).components
            if fresh { lastInput = now }
            if now - lastInput > .seconds(2) { throw SpectrumInterruption.stalled }
            let dt = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            let levels = fresh ? analyzer.levels(left: left, right: right, dt: dt) : [CGFloat](repeating: 0, count: 5)
            if levels.contains(where: { $0 > 0 }) {
                lastSignal = now
                reportedSilence = false
            } else if !reportedSilence && now - lastSignal > .seconds(6) {
                // A silent stream can also mean protected content. Do not infer a permission denial.
                await publish([])
                reportedSilence = true
            }
            if levels != previous {
                await publish(levels)
                previous = levels
            }
        }
    }
}
