import AVFAudio
import Foundation
import os

/// The state machine. Knows no frameworks — only the six ports.
///
/// Key held → microphone on, audio streams into the transcriber. Released →
/// microphone off, the stream ends, the result gets formatted and injected.
@MainActor
public final class DictationSession {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "session"
    )

    public private(set) var state: DictationState = .idle {
        didSet {
            guard state != oldValue else { return }
            // Every way out of `recording` ends the reason to keep the music
            // down — release, error, watchdog, shutdown. One place instead of
            // five, so no path can forget it.
            if oldValue == .recording { media.resumeAfterDictation(waitingForRoute: true) }
            armWatchdog()
            updateCancellable()
            onStateChange?(state)
        }
    }

    public var onStateChange: (@MainActor (DictationState) -> Void)?

    /// True while a toggle recording runs — the only dictation Esc and the
    /// HUD's × may discard. Updated before `onStateChange` fires.
    public private(set) var isCancellable = false

    /// Frequency bands of the running dictation, 0…1 each.
    public var onSpectrum: (@MainActor ([Float]) -> Void)?

    /// A finished dictation plus the dictionary's changes — the log hangs off this.
    public var onCompleted: (@MainActor (DictationOutcome) -> Void)?

    private let hotkey: any HotkeyMonitoring
    /// The second, optional push-to-talk key. `nil` when the LLM cleanup beta is
    /// off — `run()` then behaves exactly as it did with one key.
    private let llmHotkey: (any HotkeyMonitoring)?
    private let toggleHotkey: (any ToggleKeyMonitoring)?
    private let limits: DictationLimits
    private let audio: any AudioCapturing
    private let transcriber: any Transcribing
    private let formatter: any TextFormatting
    /// Runs instead of `formatter` for a dictation started on `llmHotkey`. `nil`
    /// falls back to `formatter`, same as `llmHotkey` being `nil`.
    private let llmFormatter: (any TextFormatting)?
    private let injector: any TextInjecting
    private let media: any MediaPlaybackControlling
    /// Passed in at construction rather than set later: the display drops band
    /// arrays of unexpected length, and forgetting to set it would be a silently
    /// dead meter.
    private let spectrumBandCount: Int

    private var dictationTask: Task<Void, Never>?
    /// A cancelled dictation can still be inside `openMicrophone`. The next one
    /// waits for it, or its late `closeMicrophone` would stop the new recording.
    private var cancelledTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    /// Counts dictations: this is how a straggler tells whether it still belongs
    /// to the dictation it was started for.
    private var generation = 0
    /// Which key started the dictation currently in flight — so a release of the
    /// *other* key does not end it.
    private var activeMode: DictationMode = .standard
    private var activeTrigger: DictationTrigger = .hold
    /// When the key went down, and how long it stayed down. Only the press
    /// counts towards the saved-time stat: what happens after the release is
    /// Roger's time, and charging it to the user would score the same sentence
    /// differently on the two hotkeys.
    private var speechStart: ContinuousClock.Instant?
    private var speechDuration: Duration = .zero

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
        self.llmFormatter = llmFormatter
        self.injector = injector
        self.media = media
        self.spectrumBandCount = spectrumBandCount
    }

    /// Runs until the hotkey stream(s) end. No `prepare()` here — that is the
    /// caller's; a second one reloaded the model and, on failure, left the event
    /// tap unset.
    public func run() async throws {
        let primary = try hotkey.start()
        var others: [(AsyncStream<HotkeyEvent>, KeySource)] = []
        if let llmHotkey { others.append((try llmHotkey.start(), .hold(.llmCleanup))) }
        if let toggleHotkey { others.append((try toggleHotkey.start(), .toggle)) }
        for await (source, event) in Self.merge((primary, .hold(.standard)), others) {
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

    /// Tags each hotkey's events with its source and merges them onto one
    /// stream. Finishes when the *primary* stream ends — the same contract `run()`
    /// had with a single hotkey — and cancels the others alongside it.
    private static func merge(
        _ primary: (AsyncStream<HotkeyEvent>, KeySource),
        _ others: [(AsyncStream<HotkeyEvent>, KeySource)]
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

    /// The button in the window: the same path as the key, just without holding.
    /// Always the standard formatter — there is no button for the LLM path yet.
    public func startDictation() {
        begin(mode: .standard, trigger: .button)
    }

    /// Ends whatever is currently recording, regardless of which key started it —
    /// a button press is not a key release and carries no mode of its own.
    public func stopDictation() {
        end()
    }

    public func toggleDictation() {
        state == .recording ? end() : begin(mode: .standard, trigger: .button)
    }

    /// Discards a toggle recording: nothing is transcribed, injected or logged.
    /// Held and button recordings are not cancellable.
    public func cancelDictation() {
        guard state == .recording, activeTrigger == .toggle else { return }
        Self.log.info("cancelDictation() generation=\(self.generation, privacy: .public)")
        dictationTask?.cancel()
        cancelledTask = dictationTask
        closeMicrophone(audio)
        // From here the old dictation belongs to no one, like after a timeout.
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
        // No waiting for the audio route here — on quit there is no time for it,
        // and this call blocks until the music is back.
        media.resumeAfterDictation(waitingForRoute: false)
        state = .idle
    }

    private func begin(mode: DictationMode, trigger: DictationTrigger) {
        guard state.acceptsNewDictation else { return }
        generation += 1
        let generation = self.generation
        activeMode = mode
        activeTrigger = trigger
        // Taken before the state change, so the route switch a Bluetooth headset
        // makes below counts as what it is: time the user spends holding the key.
        speechStart = ContinuousClock.now
        state = .recording
        Self.log.info("begin() generation=\(generation, privacy: .public)")
        // Before the microphone opens: with Bluetooth headsets the switch to the
        // low-quality call mode then happens while nothing is audible anyway.
        media.pauseForDictation()

        let activeFormatter: any TextFormatting = mode == .llmCleanup ? (llmFormatter ?? formatter) : formatter
        let cancelled = cancelledTask
        cancelledTask = nil

        dictationTask = Task { [audio, transcriber, activeFormatter, injector] in
            await cancelled?.value
            do {
                let beginInstant = ContinuousClock.now
                let format = await transcriber.preferredAudioFormat() ?? AudioFormat.fallback
                let formatElapsed = ContinuousClock.now - beginInstant
                Self.log.info("preferredAudioFormat resolved after \(formatElapsed, privacy: .public) generation=\(generation, privacy: .public)")

                // Released before the backend named its format: opening the
                // microphone now would hang the session in transcribing forever,
                // because the `stop()` from `end()` has already passed.
                guard self.generation == generation, self.state == .recording else {
                    Self.log.info("dictation cancelled before openMicrophone. generation=\(generation, privacy: .public)")
                    self.setState(.idle, generation: generation)
                    return
                }

                let openInstant = ContinuousClock.now
                let source = try await self.openMicrophone(audio, format: format)
                let openElapsed = ContinuousClock.now - openInstant
                Self.log.info("openMicrophone completed after \(openElapsed, privacy: .public) generation=\(generation, privacy: .public)")

                // Second check: if the release fell between opening and here, the
                // `stop()` ran into nothing.
                guard self.generation == generation, self.state == .recording else {
                    Self.log.info("dictation cancelled between open and transcribe. generation=\(generation, privacy: .public)")
                    self.closeMicrophone(audio)
                    self.setState(.idle, generation: generation)
                    return
                }

                let stream = self.metered(source, sampleRate: format.sampleRate)

                let transcribeInstant = ContinuousClock.now
                // Runs until `end()` stops the microphone and the stream ends.
                guard let raw = try await transcriber.transcribe(stream) else {
                    Self.log.info("transcribe returned nil. generation=\(generation, privacy: .public)")
                    self.setState(.idle, generation: generation)
                    return
                }
                let transcribeElapsed = ContinuousClock.now - transcribeInstant
                Self.log.info("transcribe completed after \(transcribeElapsed, privacy: .public) generation=\(generation, privacy: .public)")

                let polished = try await activeFormatter.format(raw)

                // After a cancel the text would land in an app that is long gone.
                guard self.generation == generation else { return }

                self.state = .injecting
                try await injector.inject(polished.transcript)
                self.onCompleted?(DictationOutcome(
                    raw: raw,
                    polished: polished,
                    mode: mode,
                    duration: self.speechDuration.timeInterval
                ))
                self.setState(.idle, generation: generation)
            } catch is CancellationError {
                Self.log.info("dictation cancelled via CancellationError. generation=\(generation, privacy: .public)")
                self.setState(.idle, generation: generation)
            } catch {
                Self.log.error("dictation failed: \(error.localizedDescription, privacy: .public) generation=\(generation, privacy: .public)")
                await self.fail(with: error, generation: generation)
            }
        }
    }

    /// Taps the display onto the audio stream without holding it up.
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
        speechDuration = speechStart.map { ContinuousClock.now - $0 } ?? .zero
        state = .transcribing
        closeMicrophone(audio)
    }

    /// A hotkey release: only ends the dictation that key actually started. A
    /// stray release of the *other* key while one is recording must not cut it
    /// off — its own `begin(mode:)` was already a no-op via the state guard, but
    /// nothing before this stopped its release from acting on the wrong session.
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

    /// Off the main thread as well. The caller does not wait — the stream ends
    /// once the engine stops.
    private nonisolated func closeMicrophone(_ audio: any AudioCapturing) {
        Task.detached { audio.stop() }
    }

    private func fail(with error: any Error, generation: Int) async {
        setState(.failed(error.localizedDescription), generation: generation)
        try? await Task.sleep(for: .seconds(3))
        guard generation == self.generation, case .failed = state else { return }
        state = .idle
    }

    /// Only if the writer still belongs to the running dictation — otherwise a
    /// cancelled one overwrites the message explaining the cancel.
    private func setState(_ newState: DictationState, generation: Int) {
        guard generation == self.generation else { return }
        state = newState
    }

    /// Puts a deadline on the current state; every change re-arms it.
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

    /// Esc belongs to the toggle recording while it runs; the hold keys stand
    /// down so neither can start a second recording or end this one.
    private func updateCancellable() {
        isCancellable = state == .recording && activeTrigger == .toggle
        toggleHotkey?.setCancelArmed(isCancellable)
        hotkey.setSuspended(isCancellable)
        llmHotkey?.setSuspended(isCancellable)
    }

    private func timedOut(in expected: DictationState) {
        switch expected {
        case .recording:
            // Like a release: what was spoken is there, only the signal was missing.
            end()
        default:
            dictationTask?.cancel()
            closeMicrophone(audio)
            // From here the old dictation belongs to no one.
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
    /// Fallback in case the backend names no format.
    static let fallback: AVAudioFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!
}
