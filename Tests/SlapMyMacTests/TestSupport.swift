import XCTest
#if canImport(SlapMyMacCore)
@testable import SlapMyMacCore
#endif

// MARK: - Fakes

final class MemoryStorage: KeyValueStorage {
    var values: [String: Data] = [:]
    func data(forKey key: String) -> Data? { values[key] }
    func setData(_ data: Data, forKey key: String) { values[key] = data }
}

struct FakeInspector: AudioInspecting {
    /// Files whose contents start with "bad" are treated as corrupt.
    func inspect(_ url: URL) throws -> InspectedAudio {
        let data = try Data(contentsOf: url)
        if data.starts(with: Array("bad".utf8)) { throw CocoaError(.fileReadCorruptFile) }
        return InspectedAudio(duration: 2.5)
    }
}

struct FakeError: Error {}

@MainActor
final class FakePlayer: AudioPlaying {
    var isPlaying = false
    var onPlaybackEnded: (() -> Void)?
    var played: [UUID] = []
    var volumes: [Float] = []
    var shouldFail = false

    func play(url: URL, itemID: UUID, volume: Float) throws {
        if shouldFail { throw FakeError() }
        isPlaying = true
        played.append(itemID)
        volumes.append(volume)
    }

    func stop() { finish() }

    func finish() {
        guard isPlaying else { return }
        isPlaying = false
        onPlaybackEnded?()
    }
}

@MainActor
final class FakeSource: DetectionSource {
    var isRunning = false
    var lastDataTime: TimeInterval?
    var onCandidate: ((ImpactCandidate) -> Void)?
    var onInterrupted: (() -> Void)?
    var startCount = 0
    var stopCount = 0
    var failuresRemaining = 0
    var startsWhileRunning = 0
    var appliedSettings: DetectionSettings?

    func start(settings: DetectionSettings) throws {
        if isRunning { startsWhileRunning += 1 }
        if failuresRemaining > 0 {
            failuresRemaining -= 1
            throw FakeError()
        }
        startCount += 1
        isRunning = true
        appliedSettings = settings
    }

    func update(settings: DetectionSettings) { appliedSettings = settings }

    func stop() {
        if isRunning { stopCount += 1 }
        isRunning = false
        lastDataTime = nil
    }
}

@MainActor
final class FakePermission: MicrophonePermissionProviding {
    var status: MicrophonePermission = .granted
    var answer: MicrophonePermission = .granted
    var requestCount = 0
    var pending: (@MainActor () -> Void)?

    func request(_ completion: @escaping @MainActor () -> Void) {
        requestCount += 1
        pending = completion
    }

    func respond() {
        status = answer
        let completion = pending
        pending = nil
        completion?()
    }
}

@MainActor
final class FakeScheduler: Scheduling {
    final class Job: ScheduledTask {
        let due: TimeInterval
        let work: @MainActor () -> Void
        var cancelled = false
        init(due: TimeInterval, work: @escaping @MainActor () -> Void) {
            self.due = due
            self.work = work
        }
        func cancel() { cancelled = true }
    }

    var now: TimeInterval = 1000
    private var jobs: [Job] = []

    var pendingCount: Int { jobs.filter { !$0.cancelled }.count }

    func schedule(after seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) -> ScheduledTask {
        let job = Job(due: now + seconds, work: work)
        jobs.append(job)
        return job
    }

    /// Moves time forward, running due jobs in order.
    func advance(_ seconds: TimeInterval) {
        let end = now + seconds
        while let index = jobs.indices
            .filter({ !jobs[$0].cancelled && jobs[$0].due <= end })
            .min(by: { jobs[$0].due < jobs[$1].due }) {
            let job = jobs.remove(at: index)
            now = job.due
            job.work()
        }
        now = end
    }
}

@MainActor
final class FakeInput: InputActivityProviding {
    var seconds: TimeInterval = 100
    func secondsSinceLastInput() -> TimeInterval { seconds }
}

// MARK: - Harness

func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("SlapMyMacTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@discardableResult
func writeFile(_ name: String, in directory: URL, contents: String = "audio") throws -> URL {
    let url = directory.appendingPathComponent(name)
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(contents.utf8).write(to: url)
    return url
}

func candidate(peak: Double = -6, rise: Double = 40, rejection: RejectionReason? = nil) -> ImpactCandidate {
    ImpactCandidate(onsetTime: 1, peakDB: peak, riseDB: rise, decayDB: 30,
                    lowBandRatio: 0.7, rejection: rejection)
}

@MainActor
struct Harness {
    let root: URL
    let storage = MemoryStorage()
    let player = FakePlayer()
    let source = FakeSource()
    let permission = FakePermission()
    let scheduler = FakeScheduler()
    let input = FakeInput()
    let settings: SettingsManager
    let diagnostics: DiagnosticsManager
    let library: AudioLibraryManager
    let coordinator: TriggerCoordinator
    let monitoring: MonitoringService

    init(detectionOn: Bool = true) throws {
        let root = try makeTemporaryDirectory()
        self.root = root
        let scheduler = self.scheduler
        settings = SettingsManager(storage: storage)
        settings.update {
            $0.detectionEnabled = detectionOn
            $0.method = .microphone
        }
        diagnostics = DiagnosticsManager(fileURL: nil)
        library = AudioLibraryManager(rootDirectory: root.appendingPathComponent("Library"))
        try library.load()
        coordinator = TriggerCoordinator(
            library: library, player: player, settings: settings,
            diagnostics: diagnostics, clock: { MainActor.assumeIsolated { scheduler.now } })
        monitoring = MonitoringService(
            source: source, permission: permission, scheduler: scheduler, input: input,
            settings: settings, coordinator: coordinator, diagnostics: diagnostics,
            clock: { MainActor.assumeIsolated { scheduler.now } })
    }

    /// Imports files and selects the first as the active voice.
    @discardableResult
    func addVoices(_ names: [String] = ["one.mp3"], select: Bool = true) throws -> [AudioItem] {
        let sources = try names.map { try writeFile($0, in: root.appendingPathComponent("Originals")) }
        let report = AudioImporter(audioDirectory: library.audioDirectory, inspector: FakeInspector())
            .run(sources)
        try library.add(report.imported)
        if select, let first = report.imported.first { try library.setActive(first.id) }
        return report.imported
    }

    /// Delivers a hit as the real source would, with fresh audio.
    func hit(_ value: ImpactCandidate = candidate()) {
        source.lastDataTime = scheduler.now
        source.onCandidate?(value)
    }
}
