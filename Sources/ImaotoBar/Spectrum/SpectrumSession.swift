import AppKit
import Combine

enum SpectrumInterruption: Error {
    case processUnavailable, outputChanged, stalled
}

@MainActor
final class SpectrumMeter: ObservableObject {
    @Published private(set) var levels = [CGFloat](repeating: 0, count: 5)

    func update(_ frame: [CGFloat]) {
        let next = frame.count == 5 ? frame : [CGFloat](repeating: 0, count: 5)
        if next != levels { levels = next }
    }
}

@MainActor
final class SpectrumSession: ObservableObject {
    enum Issue { case unavailable, silent }
    typealias Capture = @MainActor (pid_t, @escaping @MainActor ([CGFloat]) -> Void) async throws -> Void
    let meter = SpectrumMeter()
    @Published private(set) var issue: Issue?
    private var source: MediaSource?
    private var sleeping = false
    private var generation = 0
    private var work: Task<Void, Never>?
    private var observers = Set<AnyCancellable>()
    private let resolve: (MediaSource) -> pid_t?
    private let capture: Capture

    init(workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         resolve: @escaping (MediaSource) -> pid_t? = { source in
             NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleIdentifier)
                 .first(where: { !$0.isTerminated })?.processIdentifier
         },
         capture: @escaping Capture = { pid, publish in
             try await PlayerSpectrum.run(pid: pid, publish: publish)
         }) {
        self.resolve = resolve
        self.capture = capture
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.publisher(for: name).receive(on: DispatchQueue.main)
                .sink { [weak self] note in self?.handle(note) }
                .store(in: &observers)
        }
    }

    private func handle(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification:
            sleeping = true
        case NSWorkspace.didWakeNotification:
            sleeping = false
        default:
            guard let source,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == source.bundleIdentifier else { return }
        }
        restart()
    }

    private var panelSources: [UUID: MediaSource] = [:]

    func request(_ next: MediaSource?, forPanel id: UUID) {
        panelSources[id] = next
        select(next ?? panelSources.values.first)
    }

    func select(_ next: MediaSource?) {
        guard source != next else { return }
        source = next
        restart()
    }

    func retry() { restart() }

    private func restart() {
        generation &+= 1
        let prior = work
        prior?.cancel()
        meter.update([])
        issue = nil
        // A cancelled tap may still be tearing down or waiting for a permission prompt.
        // Wait for its cleanup before ever opening a second tap.
        guard let source, !sleeping else { return }
        work = Task { [weak self, capture, resolve, generation] in
            await prior?.value
            var failures = 0
            while !Task.isCancelled {
                let start = ContinuousClock.now
                do {
                    guard let pid = resolve(source), pid > 0 else {
                        throw SpectrumInterruption.processUnavailable
                    }
                    try await capture(pid) { [weak self] frame in
                        guard !Task.isCancelled, let self, self.generation == generation else { return }
                        self.meter.update(frame)
                        if frame.isEmpty {
                            self.issue = .silent
                        } else if self.issue != nil && frame.contains(where: { $0 > 0 }) {
                            self.issue = nil
                        }
                    }
                    return
                } catch {
                    guard !Task.isCancelled, let self, self.generation == generation else { return }
                    self.meter.update([])
                    // Permission and format failures need user action. Never loop on them.
                    if start.duration(to: .now) > .seconds(10) { failures = 0 }
                    guard error is SpectrumInterruption, failures < 3 else {
                        self.issue = .unavailable
                        return
                    }
                    failures += 1
                    try? await Task.sleep(for: .milliseconds(250 * failures * failures))
                }
            }
        }
    }

    func stop() async {
        panelSources.removeAll()
        select(nil)
        await work?.value
    }

    deinit { work?.cancel() }
}
