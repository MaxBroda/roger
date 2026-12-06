import AVFAudio
import Foundation
import Testing

@testable import RogerCore

/// The second hotkey shares one `DictationSession` with the first instead of
/// getting its own (see the LLM-cleanup-hotkey plan) — the guard that makes
/// that safe is `state`/`activeMode`, not a second state machine. These pin
/// down the two ways that guard could quietly fail: the other key starting a
/// second recording, or the other key's release cutting the running one off.
@MainActor
struct DictationSessionModeTests {
    /// `send` before `run()` has called `start()` would drop the event on the
    /// floor (`continuation` still `nil`) — `waitUntilStarted()` closes that race
    /// instead of papering over it with a sleep.
    private final class FakeHotkey: ToggleKeyMonitoring, @unchecked Sendable {
        private var continuation: AsyncStream<HotkeyEvent>.Continuation?
        private var hasStarted = false
        private var startContinuation: CheckedContinuation<Void, Never>?
        private(set) var isSuspended = false
        private(set) var isCancelArmed = false

        func setSuspended(_ suspended: Bool) { isSuspended = suspended }
        func setCancelArmed(_ armed: Bool) { isCancelArmed = armed }

        func start() throws -> AsyncStream<HotkeyEvent> {
            let (stream, continuation) = AsyncStream<HotkeyEvent>.makeStream()
            self.continuation = continuation
            hasStarted = true
            startContinuation?.resume()
            startContinuation = nil
            return stream
        }

        func stop() {
            continuation?.finish()
            continuation = nil
        }

        func send(_ event: HotkeyEvent) {
            continuation?.yield(event)
        }

        func waitUntilStarted() async {
            if hasStarted { return }
            await withCheckedContinuation { startContinuation = $0 }
        }
    }

    private struct FakeAudio: AudioCapturing {
        func start(outputFormat: AVAudioFormat) throws -> AsyncStream<AudioChunk> {
            AsyncStream { $0.finish() }
        }
        func stop() {}
    }

    /// A microphone that keeps delivering until `stop()` — the toggle tests need
    /// a recording that only ends when the session ends it.
    private final class HoldingAudio: AudioCapturing, @unchecked Sendable {
        private var continuation: AsyncStream<AudioChunk>.Continuation?

        func start(outputFormat: AVAudioFormat) throws -> AsyncStream<AudioChunk> {
            let (stream, continuation) = AsyncStream<AudioChunk>.makeStream()
            self.continuation = continuation
            return stream
        }

        func stop() {
            continuation?.finish()
            continuation = nil
        }
    }

    /// The first `start()` takes a while, like a capture device that needs
    /// seconds to open. A bounded sleep, not a semaphore: `start()` runs on the
    /// cooperative pool, and a thread held there indefinitely starves every
    /// other test on a runner with few cores.
    private final class SlowStartAudio: AudioCapturing, @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: AsyncStream<AudioChunk>.Continuation?
        private var starts = 0
        private var finishedStarts = 0
        private var running = false

        var startCount: Int { lock.withLock { starts } }
        var finishedStartCount: Int { lock.withLock { finishedStarts } }
        var isRunning: Bool { lock.withLock { running } }

        func start(outputFormat: AVAudioFormat) throws -> AsyncStream<AudioChunk> {
            let isFirst = lock.withLock { starts += 1; return starts == 1 }
            if isFirst { Thread.sleep(forTimeInterval: 0.2) }
            let (stream, continuation) = AsyncStream<AudioChunk>.makeStream()
            lock.withLock {
                self.continuation = continuation
                running = true
                finishedStarts += 1
            }
            return stream
        }

        func stop() {
            lock.withLock {
                continuation?.finish()
                continuation = nil
                running = false
            }
        }
    }

    /// Blocks `transcribe` until the test opens the gate — the window in which
    /// the cross-key guard has to hold.
    private actor Gate {
        private var isOpen = false
        private var continuation: CheckedContinuation<Void, Never>?

        func open() {
            isOpen = true
            continuation?.resume()
            continuation = nil
        }

        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { continuation = $0 }
        }
    }

    private struct FakeTranscriber: Transcribing {
        let gate: Gate
        let text: String
        func prepare() async throws {}
        func preferredAudioFormat() async -> AVAudioFormat? { nil }
        func transcribe(_ audio: AsyncStream<AudioChunk>) async throws -> Transcript? {
            for await _ in audio {}
            await gate.wait()
            return Transcript(text)
        }
    }

    private struct TaggingFormatter: TextFormatting {
        let tag: String
        func format(_ transcript: Transcript) async throws -> FormattingResult {
            FormattingResult(transcript: transcript.replacingText("\(tag):\(transcript.text)"))
        }
    }

    private final class FakeInjector: TextInjecting, @unchecked Sendable {
        private(set) var injected: [String] = []
        func inject(_ transcript: Transcript) async throws { injected.append(transcript.text) }
    }

    private struct FakeMedia: MediaPlaybackControlling {
        func warmUp() {}
        func pauseForDictation() {}
        func resumeAfterDictation(waitingForRoute: Bool) {}
    }

    private func waitUntil(
        timeout: Duration = .seconds(1),
        _ condition: () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("condition not met within \(timeout)")
    }

    @Test func zweiteTasteWaehltDenLLMFormatterUndFremdeTastenStörenNicht() async throws {
        let primaryHotkey = FakeHotkey()
        let secondaryHotkey = FakeHotkey()
        let injector = FakeInjector()
        let gate = Gate()

        let session = DictationSession(
            hotkey: primaryHotkey,
            llmHotkey: secondaryHotkey,
            audio: FakeAudio(),
            transcriber: FakeTranscriber(gate: gate, text: "hallo welt"),
            formatter: TaggingFormatter(tag: "STD"),
            llmFormatter: TaggingFormatter(tag: "LLM"),
            injector: injector,
            media: FakeMedia(),
            spectrumBandCount: 1
        )

        let runTask = Task { try? await session.run() }
        defer { runTask.cancel() }
        await primaryHotkey.waitUntilStarted()
        await secondaryHotkey.waitUntilStarted()

        secondaryHotkey.send(.pressBegan)
        await waitUntil { session.state == .recording }

        // A press of the *other* key while this one is recording must be a
        // no-op — not a second dictation racing the same microphone.
        primaryHotkey.send(.pressBegan)
        try await Task.sleep(for: .milliseconds(20))
        #expect(session.state == .recording)

        // Releasing that other key must not cut the running one off either.
        primaryHotkey.send(.pressEnded)
        try await Task.sleep(for: .milliseconds(20))
        #expect(session.state == .recording)

        await gate.open()
        secondaryHotkey.send(.pressEnded)
        await waitUntil { injector.injected.count == 1 }

        #expect(injector.injected == ["LLM:hallo welt"])
    }

    @Test func erstTasteBleibtBeimStandardFormatter() async throws {
        let primaryHotkey = FakeHotkey()
        let secondaryHotkey = FakeHotkey()
        let injector = FakeInjector()
        let gate = Gate()
        await gate.open()

        let session = DictationSession(
            hotkey: primaryHotkey,
            llmHotkey: secondaryHotkey,
            audio: FakeAudio(),
            transcriber: FakeTranscriber(gate: gate, text: "hallo welt"),
            formatter: TaggingFormatter(tag: "STD"),
            llmFormatter: TaggingFormatter(tag: "LLM"),
            injector: injector,
            media: FakeMedia(),
            spectrumBandCount: 1
        )

        let runTask = Task { try? await session.run() }
        defer { runTask.cancel() }
        await primaryHotkey.waitUntilStarted()

        // The gate is already open, so this dictation runs to completion on its
        // own — no need to time a `.pressEnded` against it, unlike the other test.
        primaryHotkey.send(.pressBegan)
        await waitUntil { injector.injected.count == 1 }

        #expect(injector.injected == ["STD:hallo welt"])
    }

    // MARK: - Toggle recording

    @MainActor
    private final class Rig {
        let hold = FakeHotkey()
        let llm = FakeHotkey()
        let toggle = FakeHotkey()
        let injector = FakeInjector()
        let gate = Gate()
        let session: DictationSession
        private(set) var completedCount = 0
        private var runTask: Task<Void, Never>?

        init(limits: DictationLimits, audio: any AudioCapturing = HoldingAudio()) {
            session = DictationSession(
                hotkey: hold,
                llmHotkey: llm,
                toggleHotkey: toggle,
                audio: audio,
                transcriber: FakeTranscriber(gate: gate, text: "hallo welt"),
                formatter: TaggingFormatter(tag: "STD"),
                llmFormatter: TaggingFormatter(tag: "LLM"),
                injector: injector,
                media: FakeMedia(),
                spectrumBandCount: 1,
                limits: limits
            )
            session.onCompleted = { [weak self] _ in self?.completedCount += 1 }
        }

        func start() async {
            let session = self.session
            runTask = Task { try? await session.run() }
            await hold.waitUntilStarted()
            await llm.waitUntilStarted()
            await toggle.waitUntilStarted()
        }

        func stop() {
            runTask?.cancel()
        }
    }

    private func makeRig(
        limits: DictationLimits = .default,
        gateOpen: Bool = true
    ) async -> Rig {
        let rig = Rig(limits: limits)
        if gateOpen { await rig.gate.open() }
        await rig.start()
        return rig
    }

    @Test func toggleStartetUndEndetUndFügtEinmalEin() async throws {
        let rig = await makeRig()
        defer { rig.stop() }

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }
        try await Task.sleep(for: .milliseconds(20))
        #expect(rig.session.state == .recording)
        #expect(rig.session.isCancellable)

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.injector.injected.count == 1 }
        await waitUntil { rig.session.state == .idle }

        #expect(rig.injector.injected == ["STD:hallo welt"])
        #expect(rig.completedCount == 1)
        #expect(!rig.hold.isSuspended)
        #expect(!rig.llm.isSuspended)
        #expect(!rig.toggle.isCancelArmed)
    }

    @Test func pushToTalkStörtEineToggleAufnahmeNicht() async throws {
        let rig = await makeRig()
        defer { rig.stop() }

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }

        rig.hold.send(.pressBegan)
        rig.hold.send(.pressEnded)
        rig.llm.send(.pressBegan)
        rig.llm.send(.pressEnded)
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.session.state == .recording)
        #expect(rig.injector.injected.isEmpty)

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.injector.injected.count == 1 }
        #expect(rig.injector.injected == ["STD:hallo welt"])
    }

    @Test func toggleStörtEineGehalteneAufnahmeNicht() async throws {
        let rig = await makeRig()
        defer { rig.stop() }

        rig.llm.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }

        rig.toggle.send(.pressBegan)
        rig.toggle.send(.cancelRequested)
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.session.state == .recording)
        #expect(!rig.session.isCancellable)

        rig.llm.send(.pressEnded)
        await waitUntil { rig.injector.injected.count == 1 }
        #expect(rig.injector.injected == ["LLM:hallo welt"])
    }

    @Test func escBrichtDieToggleAufnahmeAbOhneEinzufügen() async throws {
        let rig = await makeRig()
        defer { rig.stop() }

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }
        // The hold keys stand down before Esc can arrive: the cancelling press
        // cannot also start a push-to-talk recording.
        #expect(rig.hold.isSuspended)
        #expect(rig.llm.isSuspended)
        #expect(rig.toggle.isCancelArmed)

        rig.toggle.send(.cancelRequested)
        await waitUntil { rig.session.state == .idle }
        try await Task.sleep(for: .milliseconds(30))

        #expect(rig.session.state == .idle)
        #expect(rig.injector.injected.isEmpty)
        #expect(rig.completedCount == 0)
        #expect(!rig.session.isCancellable)
        #expect(!rig.hold.isSuspended)
        #expect(!rig.toggle.isCancelArmed)
    }

    @Test func nachDemAbbruchStartetDieNächsteAufnahmeSauber() async throws {
        let rig = await makeRig()
        defer { rig.stop() }

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }
        rig.session.cancelDictation()
        await waitUntil { rig.session.state == .idle }

        rig.hold.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }
        #expect(!rig.session.isCancellable)
        rig.hold.send(.pressEnded)
        await waitUntil { rig.injector.injected.count == 1 }
        #expect(rig.completedCount == 1)
    }

    @Test func späterMikrofonstartNachAbbruchStopptDieNeueAufnahmeNicht() async throws {
        let audio = SlowStartAudio()
        let rig = Rig(limits: .default, audio: audio)
        await rig.gate.open()
        await rig.start()
        defer { rig.stop() }

        rig.toggle.send(.pressBegan)
        await waitUntil { audio.startCount == 1 }
        rig.session.cancelDictation()
        rig.toggle.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }

        // Both starts back: only then could the old dictation's late close hit.
        await waitUntil { audio.finishedStartCount == 2 }
        try await Task.sleep(for: .milliseconds(30))
        #expect(audio.isRunning)
        #expect(rig.session.state == .recording)

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.injector.injected.count == 1 }
        #expect(rig.completedCount == 1)
    }

    @Test func knopfAufnahmeIstNichtAbbrechbar() async throws {
        let rig = await makeRig()
        defer { rig.stop() }

        rig.session.startDictation()
        await waitUntil { rig.session.state == .recording }
        #expect(!rig.session.isCancellable)

        rig.session.cancelDictation()
        rig.toggle.send(.pressBegan)
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.session.state == .recording)

        rig.session.stopDictation()
        await waitUntil { rig.injector.injected.count == 1 }
    }

    @Test func knopfBeendetEineToggleAufnahmeMitEinfügen() async throws {
        let rig = await makeRig()
        defer { rig.stop() }

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }
        rig.session.stopDictation()
        await waitUntil { rig.injector.injected.count == 1 }
    }

    // MARK: - Limits

    @Test func toggleAufnahmeÜberlebtDasAufnahmeLimit() async throws {
        let rig = await makeRig(limits: .init(recording: .milliseconds(40), finishing: .seconds(1)))
        defer { rig.stop() }

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }
        try await Task.sleep(for: .milliseconds(150))
        #expect(rig.session.state == .recording)

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.injector.injected.count == 1 }
    }

    @Test func gehalteneAufnahmeEndetWeiterAmAufnahmeLimit() async throws {
        let rig = await makeRig(limits: .init(recording: .milliseconds(40), finishing: .seconds(1)))
        defer { rig.stop() }

        rig.hold.send(.pressBegan)
        await waitUntil { rig.injector.injected.count == 1 }
    }

    @Test func abschlussLimitGiltAuchNachEinerToggleAufnahme() async throws {
        let rig = await makeRig(
            limits: .init(recording: .seconds(1), finishing: .milliseconds(40)),
            gateOpen: false
        )
        defer { rig.stop() }

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }
        rig.toggle.send(.pressBegan)
        await waitUntil {
            if case .failed = rig.session.state { return true }
            return false
        }
        #expect(rig.injector.injected.isEmpty)
        #expect(!rig.hold.isSuspended)
        #expect(!rig.toggle.isCancelArmed)
        await rig.gate.open()
    }

    @Test func shutdownGibtDieTastenWiederFrei() async throws {
        let rig = await makeRig()
        defer { rig.stop() }

        rig.toggle.send(.pressBegan)
        await waitUntil { rig.session.state == .recording }
        rig.session.shutdown()

        #expect(rig.session.state == .idle)
        #expect(!rig.session.isCancellable)
        #expect(!rig.hold.isSuspended)
        #expect(!rig.toggle.isCancelArmed)
        #expect(rig.injector.injected.isEmpty)
    }
}
