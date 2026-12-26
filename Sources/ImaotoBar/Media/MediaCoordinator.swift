import AppKit
import Combine
import OSLog

@MainActor
final class MediaCoordinator: MediaProvider {
    let identifier = "media-coordinator"
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)?
    var onMediaChanged: ((MediaInfo?) -> Void)?

    private let logger = Logger(subsystem: "com.marguerite.imaotobar", category: "NowPlaying")
    private let settings: AppSettings
    private let players: [MediaSource: any PlayerProvider]
    private let workspace: NotificationCenter?
    private let events: NotificationCenter
    private var eventBatch: Task<Void, Never>?
    private var signalled = Set<MediaSource>()
    private let isRunning: (MediaSource) -> Bool
    private var subscriptions = Set<AnyCancellable>()
    private var schedules = [MediaSource: RefreshSchedule]()
    private var forcePublish = false
    private var lastPublishedMedia: MediaInfo?
    private var monitoring = false
    private var sleeping = false
    private var revision = 0
    private var readTask: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    init(settings: AppSettings,
         providers: [any PlayerProvider] = [AppleMusicProvider(), SpotifyProvider()],
         workspace: NotificationCenter? = NSWorkspace.shared.notificationCenter,
         events: NotificationCenter = DistributedNotificationCenter.default(),
         isRunning: @escaping (MediaSource) -> Bool = {
             !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleIdentifier).isEmpty
         }) {
        self.settings = settings
        self.players = Dictionary(uniqueKeysWithValues: providers.map { ($0.source, $0) })
        self.workspace = workspace
        self.events = events
        self.isRunning = isRunning
    }

    static func select(_ order: [MediaSource], read: (MediaSource) async -> MediaInfo?) async -> MediaInfo? {
        var pausedCandidate: MediaInfo?
        for id in order {
            guard let info = await read(id) else { continue }
            if info.playbackState == .playing { return info }
            if pausedCandidate == nil { pausedCandidate = info }
        }
        return pausedCandidate
    }

    func startMonitoring() {
        guard !monitoring else { return }
        monitoring = true
        sleeping = false
        settings.$mediaSourcePriority.removeDuplicates().dropFirst()
            .sink { [weak self] _ in self?.resync() }
            .store(in: &subscriptions)

        for (source, player) in players {
            guard let name = player.playbackNotification else { continue }
            events.publisher(for: name).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.playbackChanged(source) }
                .store(in: &subscriptions)
        }

        if let workspace {
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                workspace.publisher(for: name).receive(on: DispatchQueue.main)
                    .sink { [weak self] note in
                        guard let self,
                              let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                              self.players.keys.contains(where: { $0.bundleIdentifier == app.bundleIdentifier })
                        else { return }
                        self.resync()
                    }.store(in: &subscriptions)
            }
            workspace.publisher(for: NSWorkspace.willSleepNotification).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.suspend() }.store(in: &subscriptions)
            workspace.publisher(for: NSWorkspace.didWakeNotification).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.wake() }.store(in: &subscriptions)
        }
        resync()
    }

    // Notifications carry no trusted metadata. Coalesce hints in a fixed window,
    // then ask only the affected players. Never let a burst postpone a read forever.
    private func playbackChanged(_ source: MediaSource) {
        guard monitoring, !sleeping, isRunning(source),
              schedules[source]?.failures ?? 0 == 0 else { return }
        signalled.insert(source)
        guard eventBatch == nil else { return }
        revision += 1
        timer?.cancel()
        eventBatch = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self else { return }
            self.eventBatch = nil
            for id in self.signalled { self.schedules[id]?.signal() }
            self.signalled.removeAll()
            self.schedule()
        }
    }

    private func cancelBatch() {
        eventBatch?.cancel()
        eventBatch = nil
        signalled.removeAll()
    }

    func stopMonitoring() {
        monitoring = false
        subscriptions.removeAll()
        suspend()
    }

    private func suspend() {
        cancelBatch()
        sleeping = true
        revision += 1
        timer?.cancel()
        timer = nil
        readTask?.cancel()
        schedules.removeAll()
    }

    private func wake() {
        sleeping = false
        resync()
    }

    func refreshAfterFavoriteChange() {
        // The manager may have already shown the confirmed write while a read was in flight.
        forcePublish = true
        resync()
    }

    func resync() {
        guard monitoring, !sleeping else { return }
        cancelBatch()
        schedules.removeAll()
        revision += 1
        schedule()
    }

    // Only the timer is replaced. A reader already in flight finishes before its successor starts.
    private func schedule(at deadline: ContinuousClock.Instant = .now) {
        timer?.cancel()
        guard readTask == nil, eventBatch == nil else { return }
        timer = Task { [weak self] in
            if deadline > .now {
                try? await Task.sleep(until: deadline, clock: .continuous)
            }
            guard !Task.isCancelled, let self else { return }
            self.timer = nil
            self.readTask = Task { [weak self] in await self?.refresh() }
        }
    }

    private func refresh() async {
        let version = revision
        defer {
            readTask = nil
            if monitoring && !sleeping {
                if version != revision || Task.isCancelled {
                    schedule()
                } else if let next = schedules.values.map(\.deadline).min() {
                    schedule(at: next)
                }
            }
        }
        guard monitoring, !sleeping, !Task.isCancelled else { return }
        var visited = Set<MediaSource>()
        let selected = await Self.select(settings.mediaSourcePriority) { source in
            guard version == self.revision, let player = self.players[source],
                  self.isRunning(source) else { return nil }
            visited.insert(source)
            var state = self.schedules[source] ?? RefreshSchedule()
            if state.deadline > .now { return state.media }
            do {
                let info = try await player.read()
                state.success(info)
            } catch {
                guard !Task.isCancelled else { return nil }
                state.failed(error)
                self.logger.error("Failed to read \(source.rawValue, privacy: .public): \(String(describing: error), privacy: .private)")
            }
            guard version == self.revision else { return nil }
            self.schedules[source] = state
            return state.media
        }
        guard version == revision, !Task.isCancelled else { return }
        // Re-read a previously masked lower-priority player when it becomes relevant again.
        schedules = schedules.filter { visited.contains($0.key) }
        onIssuesChanged?(schedules.compactMapValues { $0.issue })
        if selected == nil, let previous = lastPublishedMedia,
           let state = schedules[previous.application], state.failures == 1,
           state.issue == .timeout || state.issue == .failed {
            return
        }
        if forcePublish || selected != lastPublishedMedia {
            forcePublish = false
            lastPublishedMedia = selected
            onMediaChanged?(selected)
        }
    }
}
