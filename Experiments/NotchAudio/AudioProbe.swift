import AppKit
import CoreAudio
import Accelerate

let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/notch-audio/audio-result.txt")
FileManager.default.createFile(atPath: base.path, contents: nil)
let logFile = try FileHandle(forWritingTo: base)
func log(_ text: String) { try? logFile.write(contentsOf: Data((text+"\n").utf8)) }
func check(_ status: OSStatus, _ step: String) {
    log("\(step) status=\(status)")
    if status != 0 { exit(1) }
}
func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}
let target = pid_t(CommandLine.arguments.dropFirst().first ?? "") ?? 0
guard target != 0 else { exit(2) }
var listAddress = address(kAudioHardwarePropertyProcessObjectList)
var bytes: UInt32 = 0
check(AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &listAddress, 0, nil, &bytes), "process-list-size")
var processes = [AudioObjectID](repeating: 0, count: Int(bytes)/4)
check(processes.withUnsafeMutableBytes {
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &listAddress, 0, nil, &bytes, $0.baseAddress!)
}, "process-list")
var selected: [AudioObjectID] = []
for process in processes {
    var pid: pid_t = 0
    var size = UInt32(MemoryLayout<pid_t>.size)
    var property = address(kAudioProcessPropertyPID)
    if AudioObjectGetPropertyData(process, &property, 0, nil, &size, &pid) == 0 && pid == target {
        selected.append(process)
    }
}
log("targetPID=\(target) audioProcessIDs=\(selected)")
guard !selected.isEmpty else { exit(3) }
let description = CATapDescription(stereoMixdownOfProcesses: selected)
description.name = "ImaotoBar Audio Feasibility"
description.isPrivate = true
description.muteBehavior = .unmuted
var tap: AudioObjectID = 0
check(AudioHardwareCreateProcessTap(description, &tap), "create-tap")
defer { log("destroy-tap status=\(AudioHardwareDestroyProcessTap(tap))") }
var format = AudioStreamBasicDescription()
bytes = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
var formatAddress = address(kAudioTapPropertyFormat)
check(AudioObjectGetPropertyData(tap, &formatAddress, 0, nil, &bytes, &format), "tap-format")
log("format rate=\(format.mSampleRate) channels=\(format.mChannelsPerFrame) bits=\(format.mBitsPerChannel) flags=\(format.mFormatFlags)")
guard format.mBitsPerChannel == 32 && format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else { exit(4) }
let config: [String:Any] = [
    kAudioAggregateDeviceNameKey:"ImaotoBar Audio Probe",
    kAudioAggregateDeviceUIDKey:UUID().uuidString,
    kAudioAggregateDeviceIsPrivateKey:true,
    kAudioAggregateDeviceTapAutoStartKey:true,
    kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:description.uuid.uuidString,
                                     kAudioSubTapDriftCompensationKey:true]]
]
var device: AudioObjectID = 0
check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &device), "create-device")
defer { log("destroy-device status=\(AudioHardwareDestroyAggregateDevice(device))") }
let queue = DispatchQueue(label:"probe.audio")
final class Stats: @unchecked Sendable {
    var callbacks = 0
    var count = 0
    var sum: Double = 0
    var peak: Float = 0
    var ring: [Float] = []
}
let stats = Stats()
var proc: AudioDeviceIOProcID?
check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, _, _, _ in
    let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating:input))
    stats.callbacks += 1
    guard let buffer = buffers.first, let data = buffer.mData else { return }
    let floats = data.assumingMemoryBound(to: Float.self)
    let count = Int(buffer.mDataByteSize)/4
    let stride = max(1,Int(buffer.mNumberChannels))
    for i in Swift.stride(from:0,to:count,by:stride) {
        let sample = floats[i]
        guard sample.isFinite else { continue }
        stats.sum += Double(sample*sample)
        stats.peak = max(stats.peak,abs(sample))
        stats.count += 1
        if stats.ring.count == 1024 { stats.ring.removeFirst(512) }
        stats.ring.append(sample)
    }
}, "create-io")
defer { log("destroy-io status=\(AudioDeviceDestroyIOProcID(device,proc!))") }
check(AudioDeviceStart(device,proc), "start")
defer { log("stop status=\(AudioDeviceStop(device,proc))") }
let fft = vDSP_DFT_zop_CreateSetup(nil,1024,.FORWARD)!
defer { vDSP_DFT_DestroySetup(fft) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
var panel: NSPanel?
var bars: [CALayer] = []
if let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }),
   let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
    let width = right.minX - left.maxX
    let frame = NSRect(x:left.maxX-52, y:screen.frame.maxY-screen.safeAreaInsets.top,
                       width:width+104, height:screen.safeAreaInsets.top)
    let window = NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    window.level = .statusBar
    window.isOpaque=false; window.backgroundColor = .clear; window.hasShadow=false
    window.ignoresMouseEvents=true
    window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
    let content=NSView(frame:NSRect(origin:.zero,size:frame.size))
    content.wantsLayer=true
    content.layer?.backgroundColor=NSColor.black.cgColor
    content.layer?.cornerRadius=10
    let label=NSTextField(labelWithString:"♫")
    label.textColor = .white
    label.frame=NSRect(x:15,y:5,width:24,height:22)
    content.addSubview(label)
    for i in 0..<5 {
        let bar=CALayer()
        bar.backgroundColor=NSColor.white.cgColor
        bar.cornerRadius=1.5
        bar.frame=CGRect(x:width+64+Double(i)*6,y:8,width:3,height:2)
        content.layer?.addSublayer(bar)
        bars.append(bar)
    }
    window.contentView=content
    window.orderFrontRegardless()
    panel=window
}
defer { panel?.orderOut(nil) }
var frames = 0
var changedFrames = 0
var previous: [CGFloat] = []
for frame in 1...200 {
    RunLoop.current.run(until:Date().addingTimeInterval(0.05))
    var levels = [CGFloat](repeating:0,count:5)
    queue.sync {
        var dominant: Double = 0
        if stats.ring.count >= 1024 {
            var input = Array(stats.ring.suffix(1024))
            var window = [Float](repeating:0,count:1024)
            vDSP_hann_window(&window,1024,Int32(vDSP_HANN_NORM))
            vDSP_vmul(input,1,window,1,&input,1,1024)
            let zero = [Float](repeating:0,count:1024)
            var real = zero, imag = zero
            vDSP_DFT_Execute(fft,input,zero,&real,&imag)
            let power = (0..<512).map { real[$0]*real[$0]+imag[$0]*imag[$0] }
            if let index = (1..<512).max(by:{power[$0]<power[$1]}), power[index]>1e-12 {
                dominant=Double(index)*format.mSampleRate/1024
            }
            let bands=[1..<4,4..<12,12..<35,35..<120,120..<512]
            for (index,range) in bands.enumerated() {
                let amplitude=sqrt(range.map {power[$0]}.max() ?? 0)/512
                levels[index]=CGFloat(max(0,min(1,(20*log10(max(amplitude,1e-8))+70)/60)))
            }
        }
        if frame % 20 == 0 {
            log("frame=\(frame) callbacks=\(stats.callbacks) rms=\(sqrt(stats.sum/Double(max(1,stats.count)))) dominantHz=\(dominant) bands=\(levels)")
        }
        stats.sum=0;stats.count=0;stats.peak=0;stats.ring.removeAll(keepingCapacity:true)
    }
    if previous != levels { changedFrames += 1 }
    previous=levels
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (index,bar) in bars.enumerated() {
        let height=2+18*levels[index]
        bar.frame.size.height=height
        bar.frame.origin.y=(32-height)/2
    }
    CATransaction.commit()
    frames += 1
}
log("frames=\(frames) changedFrames=\(changedFrames) focusUnchanged=\(frontmost == NSWorkspace.shared.frontmostApplication?.processIdentifier)")
log("DONE")
