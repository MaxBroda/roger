import AVFAudio
import Foundation
import os

@MainActor
public final class DictationSession {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "session"
    )

    public private(set) var state: DictationState = .idle {
        didSet {
            guard state != oldValue else { return }
            if oldValue == .recording { media.resumeAfterDictation(waitingForRoute: true) }
            armWatchdog()
            updateCancellable()
            onStateChange?(state)
        }
    }

    public var onStateChange: (@MainActor (DictationState) -> Void)?

    /// True only while a toggle recording runs. Updated before `onStateChange` fires.
    public private(set) var isCancellable = false

    /// Frequency bands of the running dictation, 0…1 each.
    public var onSpectrum: (@MainActor ([Float]) -> Void)?

    public var onCompleted: (@MainActor (DictationOutcome) -> Void)?

    private let hotkey: any HotkeyMonitoring
    private let llmHotkey: (any HotkeyMonitoring)?
    private let toggleHotkey: (any ToggleKeyMonitoring)?
    private let limits: DictationLimits
    private let audio: any AudioCapturing
    private let transcriber: any Transcribing
    private let formatter: any TextFormatting
    private let llmFormatter: any TextFormatting
    private let injector: any TextInjecting
    private let media: any MediaPlaybackControlling
    private let spectrumBandCount: Int

    private var dictationTask: Task<Void, Never>?
    /// A cancelled dictation may still be opening the microphone. The next one
    /// waits for it, or the late stop would end the new recording.
    private var cancelledTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    /// Bumped per dictation and on abandon; a straggler compares it to know it is stale.
    private var generation = 0
    private var activeMode: DictationMode = .standard
    private var activeTrigger: DictationTrigger = .hold
    private var keyHeldSince: ContinuousClock.Instant?
    private var keyHeldDuration: Duration = .zero

    public init(
        hotkey: any HotkeyMonitoring,
        llmHotkey: (any HotkeyMonitoring)? = nil,
        toggleHotkey: (any ToggleKeyMonitoring)? = nil,
        audio: any AudioCapturing,
        transcriber: any Transcribing,
        formatter: any TextFormatting,
        llmFormatter: (any TextFormatting)? = nil,
        injector: any TextInjecting,
        media: any MediaPlaybackControlling,
        spectrumBandCount: Int,
        limits: DictationLimits = .default
    ) {
        self.hotkey = hotkey
        self.llmHotkey = llmHotkey
        self.toggleHotkey = toggleHotkey
        self.limits = limits
        self.audio = audio
        self.transcriber = transcriber
        self.formatter = formatter
        self.llmFormatter = llmFormatter ?? formatter
        self.injector = injector
        self.media = media
        self.spectrumBandCount = spectrumBandCount
    }

    /// Runs until the primary hotkey stream ends. The caller prepares the transcriber.
    public func run() async throws {
        let primary = try hotkey.start()
        var others: [(AsyncStream<HotkeyEvent>, KeySource)] = []
        if let llmHotkey { others.append((try llmHotkey.start(), .hold(.llmCleanup))) }
        if let toggleHotkey { others.append((try toggleHotkey.start(), .toggle)) }
        for await (source, event) in Self.merge(until: (primary, .hold(.standard)), alongside: others) {
            switch source {
            case .hold(let mode): handleHold(event, mode: mode)
            case .toggle: handleToggle(event)
            }
        }
    }

    private enum KeySource: Sendable {
        case hold(DictationMode)
        case toggle
    }

    private func handleHold(_ event: HotkeyEvent, mode: DictationMode) {
        switch event {
        case .pressBegan: begin(mode: mode, trigger: .hold)
        case .pressEnded: end(mode: mode)
        case .cancelRequested: break
        }
    }

    private func handleToggle(_ event: HotkeyEvent) {
        switch event {
        case .pressBegan:
            if state == .recording, activeTrigger == .toggle {
                end()
            } else {
                begin(mode: .standard, trigger: .toggle)
            }
        case .pressEnded: break
        case .cancelRequested: cancelDictation()
        }
    }

    private static func merge(
        until primary: (AsyncStream<HotkeyEvent>, KeySource),
        alongside others: [(AsyncStream<HotkeyEvent>, KeySource)]
    ) -> AsyncStream<(KeySource, HotkeyEvent)> {
        let (stream, continuation) = AsyncStream<(KeySource, HotkeyEvent)>.makeStream(
            bufferingPolicy: .bufferingNewest(8)
        )
        let primaryTask = Task {
            for await event in primary.0 { continuation.yield((primary.1, event)) }
            continuation.finish()
        }
        let otherTasks = others.map { events, source in
            Task {
                for await event in events { continuation.yield((source, event)) }
            }
        }
        continuation.onTermination = { _ in
            primaryTask.cancel()
            otherTasks.forEach { $0.cancel() }
        }
        return stream
    }

    public func startDictation() {
        begin(mode: .standard, trigger: .button)
    }

    public func stopDictation() {
        end()
    }

    public func toggleDictation() {
        state == .recording ? end() : begin(mode: .standard, trigger: .button)
    }

    /// Discards a toggle recording without transcribing, injecting or logging it.
    public func cancelDictation() {
        guard state == .recording, activeTrigger == .toggle else { return }
        Self.log.info("cancelDictation() generation=\(self.generation, privacy: .public)")
        dictationTask?.cancel()
        cancelledTask = dictationTask
        closeMicrophone(audio)
        generation += 1
        state = .idle
    }

    public func shutdown() {
        generation += 1
        watchdog?.cancel()
        watchdog = nil
        dictationTask?.cancel()
        audio.stop()
        hotkey.stop()
        llmHotkey?.stop()
        toggleHotkey?.stop()
        media.resumeAfterDictation(waitingForRoute: false)
        state = .idle
    }

    private func begin(mode: DictationMode, trigger: DictationTrigger) {
        guard state.acceptsNewDictation else { return }
        generation += 1
        let generation = self.generation
        activeMode = mode
        activeTrigger = trigger
        // Before the state change, so a Bluetooth route switch counts as key-held time.
        keyHeldSince = ContinuousClock.now
        state = .recording
        Self.log.info("begin() generation=\(generation, privacy: .public)")
        let musicPaused = media.pauseForDictation()

        let activeFormatter: any TextFormatting = mode == .llmCleanup ? llmFormatter : formatter
        let cancelled = cancelledTask
        cancelledTask = nil

        dictationTask = Task { [audio, transcriber, activeFormatter, injector] in
            await cancelled?.value
            // A Bluetooth headset switches to call mode when the microphone opens; the music must be silent by then.
            await musicPaused.value
            do {
                let beginInstant = ContinuousClock.now
                let format = await transcriber.preferredAudioFormat() ?? AudioFormat.fallback
                let formatElapsed = ContinuousClock.now - beginInstant
                Self.log.info("preferredAudioFormat resolved after \(formatElapsed, privacy: .public) generation=\(generation, privacy: .public)")

                // `end()` may already have stopped a microphone that was not open yet.
                guard self.generation == generation, self.state == .recording else {
                    Self.log.info("dictation cancelled before openMicrophone. generation=\(generation, privacy: .public)")
                    self.setStateIfCurrent(.idle, generation: generation)
                    return
                }

                let openInstant = ContinuousClock.now
                let source = try await self.openMicrophone(audio, format: format)
                let openElapsed = ContinuousClock.now - openInstant
                Self.log.info("openMicrophone completed after \(openElapsed, privacy: .public) generation=\(generation, privacy: .public)")

                // A release while the microphone was opening stopped nothing.
                guard self.generation == generation, self.state == .recording else {
                    Self.log.info("dictation cancelled between open and transcribe. generation=\(generation, privacy: .public)")
                    self.closeMicrophone(audio)
                    self.setStateIfCurrent(.idle, generation: generation)
                    return
                }

                let stream = self.metered(source, sampleRate: format.sampleRate)

                let transcribeInstant = ContinuousClock.now
                guard let raw = try await transcriber.transcribe(stream) else {
                    Self.log.info("transcribe returned nil. generation=\(generation, privacy: .public)")
                    self.setStateIfCurrent(.idle, generation: generation)
                    return
                }
                let transcribeElapsed = ContinuousClock.now - transcribeInstant
                Self.log.info("transcribe completed after \(transcribeElapsed, privacy: .public) generation=\(generation, privacy: .public)")

                let polished = try await activeFormatter.format(raw)

                guard self.generation == generation else { return }

                self.state = .injecting
                try await injector.inject(polished.transcript)
                self.onCompleted?(DictationOutcome(
                    raw: raw,
                    polished: polished,
                    mode: mode,
                    duration: self.keyHeldDuration.timeInterval
                ))
                self.setStateIfCurrent(.idle, generation: generation)
            } catch is CancellationError {
                Self.log.info("dictation cancelled via CancellationError. generation=\(generation, privacy: .public)")
                self.setStateIfCurrent(.idle, generation: generation)
            } catch {
                Self.log.error("dictation failed: \(error.localizedDescription, privacy: .public) generation=\(generation, privacy: .public)")
                await self.fail(with: error, generation: generation)
            }
        }
    }

    private func metered(
        _ source: AsyncStream<AudioChunk>,
        sampleRate: Double
    ) -> AsyncStream<AudioChunk> {
        guard onSpectrum != nil,
              let analyzer = SpectrumAnalyzer(
                  bandCount: spectrumBandCount,
                  sampleRate: sampleRate
              )
        else { return source }

        let (stream, continuation) = AsyncStream<AudioChunk>.makeStream(
            bufferingPolicy: .unbounded
        )
        Task { [weak self] in
            for await chunk in source {
                continuation.yield(chunk)
                let bands = analyzer.analyze(chunk)
                self?.onSpectrum?(bands)
            }
            continuation.finish()
        }
        return stream
    }

    private func end() {
        guard state == .recording else { return }
        Self.log.info("end() generation=\(self.generation, privacy: .public)")
        keyHeldDuration = keyHeldSince.map { ContinuousClock.now - $0 } ?? .zero
        state = .transcribing
        closeMicrophone(audio)
    }

    private func end(mode: DictationMode) {
        guard activeTrigger == .hold, mode == activeMode else { return }
        end()
    }

    /// `nonisolated` on purpose: opening a capture device can block for seconds,
    /// and macOS revokes the event tap when the main thread stalls.
    private nonisolated func openMicrophone(
        _ audio: any AudioCapturing,
        format: AVAudioFormat
    ) async throws -> AsyncStream<AudioChunk> {
        try audio.start(outputFormat: format)
    }

    /// Off the main thread and not awaited; the stream ends once the engine stops.
    private nonisolated func closeMicrophone(_ audio: any AudioCapturing) {
        Task.detached { audio.stop() }
    }

    private func fail(with error: any Error, generation: Int) async {
        setStateIfCurrent(.failed(error.localizedDescription), generation: generation)
        try? await Task.sleep(for: .seconds(3))
        guard generation == self.generation, case .failed = state else { return }
        state = .idle
    }

    private func setStateIfCurrent(_ newState: DictationState, generation: Int) {
        guard generation == self.generation else { return }
        state = newState
    }

    private func armWatchdog() {
        watchdog?.cancel()
        watchdog = nil

        let limit: Duration
        switch state {
        case .recording:
            guard activeTrigger != .toggle else { return }
            limit = limits.recording
        case .transcribing, .injecting: limit = limits.finishing
        case .idle, .failed: return
        }

        let generation = self.generation
        let expected = state
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: limit)
            guard let self, !Task.isCancelled,
                  self.generation == generation, self.state == expected
            else { return }
            self.timedOut(in: expected)
        }
    }

    private func updateCancellable() {
        isCancellable = state == .recording && activeTrigger == .toggle
        toggleHotkey?.setCancelArmed(isCancellable)
        hotkey.setSuspended(isCancellable)
        llmHotkey?.setSuspended(isCancellable)
    }

    private func timedOut(in expected: DictationState) {
        switch expected {
        case .recording:
            end()
        default:
            dictationTask?.cancel()
            closeMicrophone(audio)
            generation += 1
            state = .failed("Zeitüberschreitung — Diktat abgebrochen.")
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self, case .failed = self.state else { return }
                self.state = .idle
            }
        }
    }
}

enum AudioFormat {
    static let fallback: AVAudioFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!
}
