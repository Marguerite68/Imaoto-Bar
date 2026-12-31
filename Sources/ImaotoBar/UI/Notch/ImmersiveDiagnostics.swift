import AppKit
import Combine

// Opt-in counters for profiling the signed app. No track details or audio samples.
@MainActor
final class ImmersiveDiagnostics {
    private var observers = Set<AnyCancellable>()
    private var frames = 0

    init?(manager: NowPlayingManager, spectrum: SpectrumSession) {
        guard ProcessInfo.processInfo.environment["IMAOTOBAR_NOTCH_METRICS"] == "1" else { return nil }
        spectrum.meter.$levels.sink { [weak self] levels in
            if levels.contains(where: { $0 > 0 }) { self?.frames += 1 }
        }.store(in: &observers)
        Timer.publish(every: 5, on: .main, in: .common).autoconnect()
            .sink { [weak self, weak spectrum, weak manager] _ in
                guard let self, let manager, let spectrum else { return }
                let panel = NSApp.windows.compactMap { $0 as? NotchPanel }.first { $0.isVisible }
                let playback = manager.mediaInfo?.playbackState.rawValue ?? "idle"
                let issue = spectrum.issue.map { String(describing: $0) } ?? "none"
                let width = Int(panel?.frame.width ?? 0)
                let line = "notch state=\(playback) width=\(width) frames=\(self.frames) issue=\(issue)\n"
                FileHandle.standardError.write(Data(line.utf8))
                self.frames = 0
            }.store(in: &observers)
    }
}
