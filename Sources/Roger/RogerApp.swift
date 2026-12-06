import AppKit
import Observation
import RogerCore
import os

@MainActor
@Observable
public final class RogerApp {
    struct LanguageChoice: Identifiable {
        let locale: Locale
        let isInstalled: Bool
        var id: String { locale.identifier }
        var name: String { locale.nativeDisplayName }
    }

    private(set) var state: DictationState = .idle
    private(set) var bands = [Float](repeating: 0, count: Design.Spectrum.bandCount)
    private(set) var preparationMessage: String?
    private(set) var downloadFraction: Double?
    private(set) var languages: [LanguageChoice] = []
    private(set) var activeLocale: Locale?
    private(set) var hotkey: HotkeyBinding
    /// Read even while LLM cleanup is off, so Settings has a binding to show once it is on.
    private(set) var llmHotkey: HotkeyBinding
    private(set) var llmCleanupEnabled: Bool
    private(set) var toggleShortcut: ToggleShortcut
    private(set) var isCancellable = false
    private(set) var isMenuBarOnly: Bool
    private(set) var inputDeviceSelection: InputDeviceSelection
    private(set) var pausesMusicWhileDictating: Bool
    private(set) var typingSpeed: TypingSpeed
    /// Stored so the saved-time row redraws when the week turns; nothing else changes then.
    private(set) var currentWeekStart: Date = HistoryStore.weekStart(containing: Date())
    private(set) var droppedUnrecordablePinLabel: String?

    let dictionary: DictionaryStore
    let history: HistoryStore

    var onStateChange: ((DictationState) -> Void)?
    var onSpectrum: (([Float]) -> Void)?
    var onStatusChange: (() -> Void)?
    var requestActivationPolicyRefresh: (() -> Void)?

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "dictation"
    )

    private static let retryDelays: [Duration] = [.seconds(5), .seconds(20), .seconds(60)]
    private static let weekRolloverPollInterval: Duration = .seconds(3600)
    private static let failureMessageDuration: Duration = .seconds(6)
    private static let reinsertActivationDelay: Duration = .milliseconds(120)

    private let hotkeyPreference = HotkeyPreference()
    private let llmHotkeyPreference = LLMHotkeyPreference()
    private let toggleHotkeyPreference = ToggleHotkeyPreference()
    private let llmCleanupPreference = LLMCleanupPreference()
    private let menuBarModePreference = MenuBarModePreference()
    private let loginItemPreference = LoginItemPreference()
    private let inputDevicePreference = InputDevicePreference()
    private let musicPausePreference = MusicPausePreference()
    private let typingSpeedPreference = TypingSpeedPreference()
    private var transcriber: SpeechAnalyzerTranscriber?
    private var monitor: HoldKeyMonitor?
    private var llmMonitor: HoldKeyMonitor?
    private var toggleMonitor: ToggleKeyMonitor?
    private var armedRecorderCount = 0
    private var session: DictationSession?
    private var runTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var failureResetTask: Task<Void, Never>?
    private var weekRolloverTask: Task<Void, Never>?
    private var startAttempt = 0
    private var reinsertTarget: NSRunningApplication?

    public init(dictionary: DictionaryStore = DictionaryStore(), history: HistoryStore = HistoryStore()) {
        self.dictionary = dictionary
        self.history = history
        self.hotkey = hotkeyPreference.binding
        self.llmHotkey = llmHotkeyPreference.binding
        self.llmCleanupEnabled = llmCleanupPreference.isEnabled
        self.toggleShortcut = toggleHotkeyPreference.shortcut
        self.isMenuBarOnly = menuBarModePreference.isMenuBarOnly
        self.inputDeviceSelection = inputDevicePreference.selection
        self.pausesMusicWhileDictating = musicPausePreference.pausesMusic
        self.typingSpeed = typingSpeedPreference.speed
        dropPinThatCannotRecord()
        observeWake()
        observeWeekRollover()
        observeFrontmostApplication()
    }

    /// Polls: a `Task.sleep` spanning days does not survive system sleep reliably.
    private func observeWeekRollover() {
        weekRolloverTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.weekRolloverPollInterval)
                guard let self, !Task.isCancelled else { return }
                self.refreshWeek()
            }
        }
    }

    private func refreshWeek() {
        let start = HistoryStore.weekStart(containing: Date())
        guard start != currentWeekStart else { return }
        currentWeekStart = start
    }

    /// A loopback pin records digital silence. Dropped only while connected: an absent pin
    /// may be a microphone that comes back.
    private func dropPinThatCannotRecord() {
        guard case .explicit(let uid) = inputDeviceSelection,
              let pinned = AudioDeviceEnumerator.inputDevices().first(where: { $0.uid == uid }),
              !pinned.canCaptureVoice
        else { return }
        Self.log.info("Pinned input device \(pinned.name, privacy: .public) cannot capture a voice — falling back to the built-in microphone.")
        droppedUnrecordablePinLabel = pinned.name
        inputDevicePreference.store(.builtIn)
        inputDeviceSelection = .builtIn
    }

    private func observeWake() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.handleWake() }
        }
    }

    private func observeFrontmostApplication() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  application.processIdentifier != ProcessInfo.processInfo.processIdentifier
            else { return }
            Task { @MainActor [weak self] in self?.reinsertTarget = application }
        }
    }

    private func handleWake() {
        Self.log.info("System woke — checking dictation stack.")
        refreshWeek()
        resetRetryBudget()
        retryTask?.cancel()
        retryTask = nil
        // Rebuilding a live session would kill a recording in progress.
        if session == nil {
            startDictationStack()
        }
    }

    var isRunning: Bool { session != nil }

    /// Requires the permissions; the event tap fails without them.
    func startDictationStack() {
        guard session == nil else { return }
        retryTask?.cancel()
        retryTask = nil
        if case .failed = state { apply(.idle) }

        let transcriber = SpeechAnalyzerTranscriber(
            preference: LanguagePreference(),
            onDownloadProgress: { [weak self] fraction in
                Task { @MainActor in self?.reportDownload(fraction) }
            }
        )
        self.transcriber = transcriber

        let monitor = HoldKeyMonitor(binding: hotkey)
        self.monitor = monitor

        let llmMonitor = llmCleanupEnabled ? HoldKeyMonitor(binding: llmHotkey) : nil
        self.llmMonitor = llmMonitor

        let toggleMonitor = ToggleKeyMonitor(shortcut: toggleShortcut)
        toggleMonitor.setSuspended(isRecorderArmed)
        self.toggleMonitor = toggleMonitor

        let media = MediaRemotePlayback(preference: musicPausePreference)

        let dictionaryFormatter = DictionaryCorrector(store: dictionary)
        let llmFormatter: (any TextFormatting)? = llmCleanupEnabled
            ? SequentialTextFormatter(dictionaryFormatter, then: FoundationModelsFormatter())
            : nil

        let session = DictationSession(
            hotkey: monitor,
            llmHotkey: llmMonitor,
            toggleHotkey: toggleMonitor,
            audio: MicrophoneCapture(preference: inputDevicePreference),
            transcriber: transcriber,
            formatter: dictionaryFormatter,
            llmFormatter: llmFormatter,
            injector: PasteboardInjector(),
            media: media,
            spectrumBandCount: Design.Spectrum.bandCount
        )
        session.onStateChange = { [weak self, unowned session] state in
            self?.isCancellable = session.isCancellable
            self?.apply(state)
        }
        session.onSpectrum = { [weak self] bands in self?.apply(bands: bands) }
        session.onCompleted = { [weak self] outcome in
            self?.history.append(outcome)
        }
        self.session = session

        dictionary.onChange = { [weak self] dictionary in
            self?.pushContext(dictionary)
        }
        pushContext(dictionary.dictionary)

        beginPreparing("Lade Sprachmodell …")
        runTask = Task { [weak self] in
            do {
                media.warmUp()
                try await transcriber.prepare()
                self?.finishPreparing()
                await self?.refreshLanguages()
                self?.resetRetryBudget()
                try await session.run()
            } catch {
                self?.handleStackFailure(error)
            }
        }
    }

    func shutdown() {
        retryTask?.cancel()
        failureResetTask?.cancel()
        runTask?.cancel()
        session?.shutdown()
    }

    private func handleStackFailure(_ error: any Error) {
        Self.log.error("Diktatstapel gescheitert: \(error.localizedDescription, privacy: .public)")
        teardownStack()
        apply(.failed(error.localizedDescription))
        scheduleRetry()
    }

    private func teardownStack() {
        runTask?.cancel()
        runTask = nil
        dictionary.onChange = nil
        session?.shutdown()
        session = nil
        monitor = nil
        llmMonitor = nil
        toggleMonitor = nil
        isCancellable = false
        transcriber = nil
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        retryTask = nil
        guard startAttempt < Self.retryDelays.count else {
            Self.log.error("Diktatstapel bleibt aus — kein weiterer Versuch.")
            return
        }
        let delay = Self.retryDelays[startAttempt]
        startAttempt += 1
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            self.startDictationStack()
        }
    }

    private func resetRetryBudget() {
        startAttempt = 0
    }

    var canRecord: Bool { session != nil && state == .idle }
    var isRecording: Bool { state == .recording }

    func startDictation() {
        session?.startDictation()
    }

    func stopDictation() {
        session?.stopDictation()
    }

    /// ⌘V lands only in the frontmost app, and Roger is frontmost here, so the
    /// previous app is reactivated first.
    func reinsert(_ record: DictationRecord) {
        guard let transcript = Transcript(record.text) else { return }
        let target = reinsertTarget
        Task {
            if let target, !target.isTerminated {
                target.activate()
                try? await Task.sleep(for: Self.reinsertActivationDelay)
            }
            try? await PasteboardInjector().inject(transcript)
        }
    }

    func toggleDictation() {
        session?.toggleDictation()
    }

    func refreshLanguages() async {
        guard let transcriber else { return }
        let available = await transcriber.availableLocales()
        let installed = await transcriber.installedLocales()
        activeLocale = await transcriber.activeLocale()
        languages = available.map { locale in
            LanguageChoice(
                locale: locale,
                isInstalled: installed.contains { $0.matches(locale) }
            )
        }
        onStatusChange?()
    }

    func select(language locale: Locale) {
        guard let transcriber else { return }
        beginPreparing("Wechsle zu \(locale.nativeDisplayName) …")
        Task {
            do {
                try await transcriber.use(locale)
                finishPreparing()
            } catch {
                apply(.failed(error.localizedDescription))
            }
            await refreshLanguages()
        }
    }

    func rebindHotkey(to binding: HotkeyBinding) {
        guard binding != hotkey else { return }
        hotkeyPreference.store(binding)
        hotkey = binding
        monitor?.rebind(to: binding)
        onStatusChange?()
    }

    /// A toggle recording running on the old shortcut is discarded: Roger's own
    /// window is in front, so there is nowhere to inject it.
    func rebindToggleShortcut(to shortcut: ToggleShortcut) {
        guard shortcut != toggleShortcut else { return }
        toggleHotkeyPreference.store(shortcut)
        toggleShortcut = shortcut
        session?.cancelDictation()
        toggleMonitor?.rebind(to: shortcut)
        onStatusChange?()
    }

    var isRecorderArmed: Bool { armedRecorderCount > 0 }

    /// Suspends the toggle tap, which would otherwise swallow the chord before the recorder sees it.
    func setRecorderArmed(_ armed: Bool) {
        armedRecorderCount = max(0, armedRecorderCount + (armed ? 1 : -1))
        toggleMonitor?.setSuspended(isRecorderArmed)
    }

    func cancelDictation() {
        session?.cancelDictation()
    }

    func rebindLLMHotkey(to binding: HotkeyBinding) {
        guard binding != llmHotkey else { return }
        llmHotkeyPreference.store(binding)
        llmHotkey = binding
        llmMonitor?.rebind(to: binding)
        onStatusChange?()
    }

    /// Restarts the stack: `DictationSession` takes the LLM hotkey and formatter at construction.
    func setLLMCleanupEnabled(_ enabled: Bool) {
        guard enabled != llmCleanupEnabled else { return }
        llmCleanupPreference.store(enabled)
        llmCleanupEnabled = enabled
        guard session != nil else { return }
        teardownStack()
        startDictationStack()
    }

    func setMenuBarOnly(_ isMenuBarOnly: Bool) {
        guard isMenuBarOnly != self.isMenuBarOnly else { return }
        menuBarModePreference.store(isMenuBarOnly)
        self.isMenuBarOnly = isMenuBarOnly
        requestActivationPolicyRefresh?()
    }

    /// Not cached: the registration can also change in System Settings.
    var launchesAtLogin: Bool { loginItemPreference.isEnabled }

    /// Under ad-hoc signing `SMAppService` detaches the registration on every rebuild.
    func setLaunchesAtLogin(_ enabled: Bool) {
        guard enabled != launchesAtLogin else { return }
        do {
            try loginItemPreference.setEnabled(enabled)
        } catch {
            Self.log.error("Login item registration failed: \(error.localizedDescription, privacy: .public)")
        }
        onStatusChange?()
    }

    /// Takes effect on the next press; `label` names a pinned device while it is disconnected.
    func selectInputDevice(_ selection: InputDeviceSelection, label: String? = nil) {
        guard selection != inputDeviceSelection else { return }
        inputDevicePreference.store(selection, label: label)
        inputDeviceSelection = selection
        droppedUnrecordablePinLabel = nil
        onStatusChange?()
    }

    /// Takes effect on the next press.
    func setPausesMusicWhileDictating(_ pausesMusic: Bool) {
        guard pausesMusic != pausesMusicWhileDictating else { return }
        musicPausePreference.store(pausesMusic)
        pausesMusicWhileDictating = pausesMusic
    }

    /// Reads `currentWeekStart` so observers redraw when the week turns.
    var timeSavedThisWeek: SavedTime {
        history.timeSavedThisWeek(typingAt: typingSpeed, now: currentWeekStart)
    }

    func setTypingSpeed(_ speed: TypingSpeed) {
        guard speed != typingSpeed else { return }
        typingSpeedPreference.store(speed)
        typingSpeed = speed
    }

    func voiceCapableInputDevices() -> [InputDevice] {
        AudioDeviceEnumerator.dictationDevices()
    }

    /// Includes the substitute for a disconnected pin, resolved as the microphone does.
    func resolvedInputDevice() -> ResolvedInputDevice? {
        AudioDeviceEnumerator.resolve(inputDeviceSelection)
    }

    var pinnedInputDeviceLabel: String? {
        inputDevicePreference.pinnedLabel
    }

    func systemDefaultInputDevice() -> InputDevice? {
        AudioDeviceEnumerator.systemDefaultInputDevice()
    }

    var statusLine: String {
        if let downloadFraction {
            return "Lade Sprachmodell \(Int(downloadFraction * 100)) %"
        }
        if let preparationMessage { return preparationMessage }
        switch state {
        case .idle: return session == nil ? "Einrichtung nicht abgeschlossen" : "Bereit"
        case .recording: return "Aufnahme läuft"
        case .transcribing: return "Transkribiere"
        case .injecting: return "Füge ein"
        case .failed(let message): return message
        }
    }

    private func apply(_ newState: DictationState) {
        // A late download callback could otherwise leave "100 %" standing after the state moved on.
        if newState != .idle { finishPreparing() }
        state = newState
        onStateChange?(newState)
        onStatusChange?()
        armFailureReset()
    }

    private func armFailureReset() {
        failureResetTask?.cancel()
        failureResetTask = nil
        guard case .failed = state, session != nil else { return }
        failureResetTask = Task { [weak self] in
            try? await Task.sleep(for: Self.failureMessageDuration)
            guard let self, !Task.isCancelled, case .failed = self.state else { return }
            self.apply(.idle)
        }
    }

    private func apply(bands newBands: [Float]) {
        guard newBands.count == bands.count else { return }
        bands = newBands
        onSpectrum?(newBands)
    }

    private func beginPreparing(_ label: String) {
        preparationMessage = label
        downloadFraction = nil
        onStatusChange?()
    }

    private func finishPreparing() {
        guard preparationMessage != nil || downloadFraction != nil else { return }
        preparationMessage = nil
        downloadFraction = nil
        onStatusChange?()
    }

    private func reportDownload(_ fraction: Double) {
        guard preparationMessage != nil else { return }
        downloadFraction = fraction
        onStatusChange?()
    }

    private func pushContext(_ dictionary: PhraseDictionary) {
        guard let transcriber else { return }
        let phrases = dictionary.biasPhrases()
        Task { await transcriber.setContextPhrases(phrases) }
    }
}
