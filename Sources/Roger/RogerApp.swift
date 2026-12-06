import AppKit
import Observation
import RogerCore
import os

/// The application service: owns the dictation stack and is what the windows
/// see. The session knows only ports, the windows only UI — what both need lives
/// here: available languages, what is loading, what went wrong.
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
    /// What Roger is preparing — loading a model, switching language.
    private(set) var preparing: String?
    private(set) var downloadFraction: Double?
    private(set) var languages: [LanguageChoice] = []
    private(set) var activeLocale: Locale?
    private(set) var hotkey: HotkeyBinding
    /// The second, LLM-cleanup push-to-talk key — read regardless of whether the
    /// beta is on, so Settings has a binding to show once it's switched on.
    private(set) var llmHotkey: HotkeyBinding
    private(set) var llmCleanupEnabled: Bool
    private(set) var toggleShortcut: ToggleShortcut
    /// Whether the running dictation may be discarded — only a toggle
    /// recording. Read by the HUD to show its × button.
    private(set) var isCancellable = false
    /// No Dock icon, no app switcher entry, no window on launch.
    private(set) var isMenuBarOnly: Bool
    /// Which input device the microphone capture will pin at the next start.
    /// Mirrors the persisted preference so SwiftUI observes changes.
    private(set) var inputDeviceSelection: InputDeviceSelection
    /// Whether a dictation silences whatever is playing for its duration.
    private(set) var pausesMusicWhileDictating: Bool
    /// The typing speed the saved-time readout measures dictation against.
    private(set) var typingSpeed: TypingSpeed
    /// Start of the week the readout counts. Held as state rather than read from
    /// the clock on each access: the saving is the one value in the control row
    /// that goes stale on its own, and an idle Roger changes nothing else at
    /// midnight on Monday that would redraw the row.
    private(set) var currentWeekStart: Date = HistoryStore.weekStart(containing: Date())
    /// The pinned device Roger dropped at launch because a voice cannot reach
    /// it. Kept so the settings panel can say what happened instead of showing
    /// a setting that silently changed itself.
    private(set) var droppedPinLabel: String?

    let dictionary: DictionaryStore
    let history: HistoryStore

    /// Menu bar and HUD are AppKit and don't observe — they get called.
    var onStateChange: ((DictationState) -> Void)?
    var onSpectrum: (([Float]) -> Void)?
    var onStatusChange: (() -> Void)?
    /// Only the delegate can switch modes — the activation policy belongs to the
    /// process, not to this service.
    var onMenuBarModeChange: (() -> Void)?

    /// The menu bar message goes away again — stack failures also belong in the
    /// system log.
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "dictation"
    )

    /// The usual reason a stack fails to come up is a backend that is briefly
    /// unavailable — that resolves itself, just not immediately.
    private static let retryDelays: [Duration] = [.seconds(5), .seconds(20), .seconds(60)]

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
    /// A hotkey recorder in settings is a local monitor; the toggle tap would
    /// swallow Control+Esc before it ever got there.
    private var armedRecorders = 0
    private var session: DictationSession?
    private var runTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var failureResetTask: Task<Void, Never>?
    private var weekRolloverTask: Task<Void, Never>?
    private var startAttempt = 0
    /// The app that had focus right before Roger's own window took it — where a
    /// re-inserted entry belongs. Tracked continuously rather than read once, so
    /// it survives however many times the user switches between other apps
    /// before opening Roger.
    private var lastExternalApplication: NSRunningApplication?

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

    /// Hourly rather than one long sleep until Monday: a Mac spends its nights
    /// asleep, and a `Task.sleep` spanning days does not survive that reliably.
    /// An hour of lag on a weekly figure is not worth a wake-up of its own.
    private func observeWeekRollover() {
        weekRolloverTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3600))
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

    /// A pin stored before #34 can point at a loopback driver, and Roger would
    /// record digital silence from it for as long as the pin stands. Dropped on
    /// read — but only while the device is connected: an absent pin is a
    /// legitimate wait for a microphone that comes back.
    private func dropPinThatCannotRecord() {
        guard case .explicit(let uid) = inputDeviceSelection,
              let pinned = AudioDeviceEnumerator.inputDevices().first(where: { $0.uid == uid }),
              !pinned.canCaptureVoice
        else { return }
        Self.log.info("Pinned input device \(pinned.name, privacy: .public) cannot capture a voice — falling back to the built-in microphone.")
        droppedPinLabel = pinned.name
        inputDevicePreference.store(.builtIn)
        inputDeviceSelection = .builtIn
    }

    /// After sleep the CGEvent tap is often gone and the session died with it —
    /// the retry ceiling had usually run out by then, so the menu bar item stayed
    /// but the hotkey did nothing. Wake resets the count and tries once more.
    ///
    /// No teardown: `RogerApp` lives for the whole process, so the observer is
    /// released when the process exits.
    private func observeWake() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.handleWake() }
        }
    }

    /// Roger activating itself (to show a window) fires this exactly like any
    /// other app would — the filter below is what keeps it from overwriting the
    /// target with itself.
    private func observeFrontmostApplication() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  application.processIdentifier != ProcessInfo.processInfo.processIdentifier
            else { return }
            Task { @MainActor [weak self] in self?.lastExternalApplication = application }
        }
    }

    private func handleWake() {
        Self.log.info("System woke — checking dictation stack.")
        // A Mac asleep from Friday to Monday skips every hourly tick above.
        refreshWeek()
        // Retry budget starts fresh: whatever failed before sleep does not count
        // against the post-wake attempt.
        startAttempt = 0
        retryTask?.cancel()
        retryTask = nil
        // Only rebuild if the stack is actually down. A live session survives
        // sleep just fine — rebuilding would kill an active recording.
        if session == nil {
            startDictationStack()
        }
    }

    var isRunning: Bool { session != nil }

    /// Only once permissions are in place — the event tap would fail otherwise.
    func startDictationStack() {
        guard session == nil else { return }
        retryTask?.cancel()
        retryTask = nil
        // A new attempt does not start in the failed state.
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

        // A second tap and state machine only while the beta is on — off by
        // default, so most launches never pay for it.
        let llmMonitor = llmCleanupEnabled ? HoldKeyMonitor(binding: llmHotkey) : nil
        self.llmMonitor = llmMonitor

        let toggleMonitor = ToggleKeyMonitor(shortcut: toggleShortcut)
        toggleMonitor.setSuspended(armedRecorders > 0)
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

        // Terms go to recognition at launch and after every change, including one
        // made to the file from outside.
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
                // Once the stack is up, the next failure counts from zero again.
                self?.startAttempt = 0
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

    /// Tear down, report, retry: if `.failed` stayed, the event tap would be gone
    /// with it — bubble stuck, key dead, only a relaunch helps.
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
        // Three failures mean it is not about timing.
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

    var canRecord: Bool { session != nil && state == .idle }
    var isRecording: Bool { state == .recording }

    func startDictation() {
        session?.startDictation()
    }

    func stopDictation() {
        session?.stopDictation()
    }

    /// Pushes a past entry again through the same clipboard-and-paste route a
    /// live dictation uses — the wrong-focus case in the history needs a way
    /// back in that isn't "copy, then paste by hand".
    ///
    /// The button lives in Roger's own main window, so Roger is frontmost the
    /// moment this runs — reactivating the app that had focus before is what
    /// makes the paste land there instead of just sitting on the clipboard
    /// (`PasteboardInjector` skips the paste entirely while Roger is frontmost).
    func reinsert(_ record: DictationRecord) {
        guard let transcript = Transcript(record.text) else { return }
        let target = lastExternalApplication
        Task {
            if let target, !target.isTerminated {
                target.activate()
                try? await Task.sleep(for: .milliseconds(120))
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

    var isRecorderArmed: Bool { armedRecorders > 0 }

    func setRecorderArmed(_ armed: Bool) {
        armedRecorders = max(0, armedRecorders + (armed ? 1 : -1))
        toggleMonitor?.setSuspended(armedRecorders > 0)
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

    /// Wires or unwires the second hotkey and its LLM formatter. `DictationSession`
    /// takes both at construction, so toggling restacks — a brief "Lade
    /// Sprachmodell …" reload, acceptable for a setting nobody flips often.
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
        onMenuBarModeChange?()
    }

    /// Read fresh rather than cached: `SMAppService`'s registration can change
    /// from outside Roger too (System Settings → General → Login Items), the
    /// same reason ``availableInputDevices()`` below isn't cached either.
    var launchesAtLogin: Bool { loginItemPreference.isEnabled }

    /// Under ad-hoc signing `SMAppService` detaches the registration on every
    /// rebuild — the toggle will look flaky until Roger has a Developer ID (#8).
    /// Reported through the log rather than surfaced to the user: there is no
    /// action they could take about their own build's signature.
    func setLaunchesAtLogin(_ enabled: Bool) {
        guard enabled != launchesAtLogin else { return }
        do {
            try loginItemPreference.setEnabled(enabled)
        } catch {
            Self.log.error("Login item registration failed: \(error.localizedDescription, privacy: .public)")
        }
        onStatusChange?()
    }

    /// The user's persisted input-device choice. `MicrophoneCapture` re-reads
    /// this at the start of every dictation, so a change here takes effect on
    /// the next press — no stack restart needed.
    /// `label` is what to call a pinned device while it is disconnected — the
    /// UID alone tells the user nothing about which device they picked.
    func selectInputDevice(_ selection: InputDeviceSelection, label: String? = nil) {
        guard selection != inputDeviceSelection else { return }
        inputDevicePreference.store(selection, label: label)
        inputDeviceSelection = selection
        droppedPinLabel = nil
        onStatusChange?()
    }

    /// Read fresh at the start of every dictation, so switching this takes
    /// effect on the next press — like the input device above.
    func setPausesMusicWhileDictating(_ pausesMusic: Bool) {
        guard pausesMusic != pausesMusicWhileDictating else { return }
        musicPausePreference.store(pausesMusic)
        pausesMusicWhileDictating = pausesMusic
    }

    /// What dictating has saved over typing this week, at the configured speed.
    /// Derived rather than stored: a speed changed today has to apply to the
    /// entries already in the week, not only to the next one.
    ///
    /// Reading `currentWeekStart` is what makes the row redraw when the week
    /// turns — it is also a point inside the week being asked about, so it
    /// doubles as the reference date.
    var timeSavedThisWeek: SavedTime {
        history.timeSavedThisWeek(typingAt: typingSpeed, now: currentWeekStart)
    }

    func setTypingSpeed(_ speed: TypingSpeed) {
        guard speed != typingSpeed else { return }
        typingSpeedPreference.store(speed)
        typingSpeed = speed
    }

    /// Every input device a voice can reach. Read on demand from CoreAudio; the
    /// settings view calls this every time it opens. Loopback drivers are left
    /// out rather than offered and then punished — see ``InputDevice/canCaptureVoice``.
    func availableInputDevices() -> [InputDevice] {
        AudioDeviceEnumerator.dictationDevices()
    }

    /// What the next dictation will record from — including the substitute when
    /// the pinned device is not connected. Same code path the microphone uses,
    /// so the settings panel cannot claim something else.
    func resolvedInputDevice() -> ResolvedInputDevice? {
        AudioDeviceEnumerator.resolve(inputDeviceSelection)
    }

    /// The name a pinned device had when it was chosen, for the case that counts:
    /// saying which device is missing.
    var pinnedInputDeviceLabel: String? {
        inputDevicePreference.pinnedLabel
    }

    /// What macOS records from by default. A Bluetooth headset here costs
    /// playback quality as soon as *any* program opens it — worth saying, since
    /// the setting is not Roger's and the effect looks like Roger's.
    func systemDefaultInputDevice() -> InputDevice? {
        AudioDeviceEnumerator.systemDefaultInputDevice()
    }

    /// One line, the same everywhere: menu bar, title bar, status field.
    var statusLine: String {
        if let downloadFraction {
            return "Lade Sprachmodell \(Int(downloadFraction * 100)) %"
        }
        if let preparing { return preparing }
        switch state {
        case .idle: return session == nil ? "Einrichtung nicht abgeschlossen" : "Bereit"
        case .recording: return "Aufnahme läuft"
        case .transcribing: return "Transkribiere"
        case .injecting: return "Füge ein"
        case .failed(let message): return message
        }
    }

    private func apply(_ newState: DictationState) {
        // A real state ends any preparing message — otherwise a stale "loading
        // 100 %" that overtook the completion would stay up.
        if newState != .idle { finishPreparing() }
        state = newState
        onStateChange?(newState)
        onStatusChange?()
        armFailureReset()
    }

    /// `.failed` is a message, not a state to stay in — staying would leave key
    /// and button dead until relaunch. Only while the stack is up: once torn down,
    /// the failure is the truth and stays.
    private func armFailureReset() {
        failureResetTask?.cancel()
        failureResetTask = nil
        guard case .failed = state, session != nil else { return }
        failureResetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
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
        preparing = label
        downloadFraction = nil
        onStatusChange?()
    }

    private func finishPreparing() {
        guard preparing != nil || downloadFraction != nil else { return }
        preparing = nil
        downloadFraction = nil
        onStatusChange?()
    }

    private func reportDownload(_ fraction: Double) {
        guard preparing != nil else { return }
        downloadFraction = fraction
        onStatusChange?()
    }

    private func pushContext(_ dictionary: PhraseDictionary) {
        guard let transcriber else { return }
        let phrases = dictionary.biasPhrases()
        Task { await transcriber.setContextPhrases(phrases) }
    }
}
