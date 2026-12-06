import AppKit
import RogerCore
import SwiftUI

/// The settings tab of the main window: the key, the language model and how
/// Roger runs. History and dictionary have their own tabs.
struct SettingsView: View {
    let app: RogerApp

    @Environment(MainWindowNavigation.self) private var navigation: MainWindowNavigation?

    /// A list instead of a slider, because only a narrow band makes sense: below
    /// 150 ms normal typing starts a recording, above 400 ms the key feels slow.
    private static let thresholds = [150, 200, 220, 280, 350, 450]

    /// Fine enough to land on a speed that feels right, coarse enough that
    /// reaching the other end of the band does not take forty clicks.
    private static let typingSpeedStep = 5

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: Design.Space.xl) {
                    hotkeyPanel.id(SettingsPanel.pushToTalk)
                    togglePanel.id(SettingsPanel.toggle)
                    llmCleanupPanel.id(SettingsPanel.llmCleanup)
                    languagePanel.id(SettingsPanel.language)
                    microphonePanel.id(SettingsPanel.microphone)
                    modePanel.id(SettingsPanel.mode)
                    typingSpeedPanel.id(SettingsPanel.typingSpeed)
                    filesPanel.id(SettingsPanel.files)
                }
            }
            // No anchor: scroll only as far as needed. The panel first, then the
            // option under the cursor, which a tall panel (Mikrofon) can hide.
            .onChange(of: navigation?.focus) { _, focus in
                guard case .settings(let panel) = focus else { return }
                withAnimation(Design.Motion.indicate) { proxy.scrollTo(panel) }
                Task { @MainActor in scrollToCursor(proxy) }
            }
            .onChange(of: navigation?.cursor?.current) {
                scrollToCursor(proxy)
            }
        }
    }

    private func scrollToCursor(_ proxy: ScrollViewProxy) {
        guard case .settings = navigation?.focus, let option = navigation?.cursor?.current else { return }
        withAnimation(Design.Motion.indicate) { proxy.scrollTo(option) }
    }

    private func armRecorder(_ id: String) -> KeyboardOption {
        KeyboardOption(id: id) { [navigation] in navigation?.recorderArmRequest = id }
    }

    private var hotkeyPanel: some View {
        RecessedPanel("Push-to-Talk") {
            VStack(alignment: .leading, spacing: Design.Space.lg) {
                HotkeyRecorder(
                    label: KeyNames.name(of: app.hotkey.keyCode),
                    excludedKeyCode: app.llmCleanupEnabled ? app.llmHotkey.keyCode : nil,
                    onArmedChange: app.setRecorderArmed,
                    keyboardID: "ptt.change"
                ) { code, _ in
                    app.rebindHotkey(
                        to: HotkeyBinding(
                            keyCode: code,
                            holdThreshold: app.hotkey.holdThreshold,
                            replaysShortPress: HotkeyBinding.needsReplay(keyCode: code)
                        )
                    )
                }
                .keyboardOption("ptt.change", in: .settings(.pushToTalk))

                VStack(alignment: .leading, spacing: Design.Space.sm) {
                    EquipmentLabel("Haltezeit")
                    HStack(spacing: Design.Space.xs) {
                        ForEach(Self.thresholds, id: \.self) { milliseconds in
                            thresholdButton(milliseconds)
                        }
                    }
                    Text(explanation)
                        .textStyle(Design.Typography.timestamp)
                        .foregroundStyle(Design.Palette.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .keyboardArea(
            .settings(.pushToTalk),
            options: [armRecorder("ptt.change")] + Self.thresholds.map { milliseconds in
                KeyboardOption(id: "threshold.\(milliseconds)") { selectThreshold(milliseconds) }
            }
        )
    }

    private func selectThreshold(_ milliseconds: Int) {
        app.rebindHotkey(
            to: HotkeyBinding(
                keyCode: app.hotkey.keyCode,
                holdThreshold: .milliseconds(milliseconds),
                replaysShortPress: app.hotkey.replaysShortPress
            )
        )
    }

    private func thresholdButton(_ milliseconds: Int) -> some View {
        let isActive = Int(app.hotkey.holdThreshold.timeInterval * 1000) == milliseconds
        return Button {
            selectThreshold(milliseconds)
        } label: {
            Text("\(milliseconds)")
                .textStyle(Design.Typography.label)
                .foregroundStyle(isActive ? Design.Palette.accentAmber : Design.Palette.controlText)
                .frame(width: 44, height: 24)
                .background(isActive ? Design.Palette.controlBackground : Design.Palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                        .strokeBorder(
                            isActive ? Design.Palette.accentAmber : Design.Palette.controlBorder,
                            lineWidth: Design.Border.hairline
                        )
                }
        }
        .buttonStyle(.plain)
        .keyboardOption("threshold.\(milliseconds)", in: .settings(.pushToTalk))
    }

    private var explanation: String {
        app.hotkey.replaysShortPress
        ? """
          \(KeyNames.name(of: app.hotkey.keyCode)) hat schon eine Aufgabe. Roger hält jeden \
          Druck bis zum Ablauf der Haltezeit zurück und reicht ihn danach als echten \
          Tastendruck nach — die Haltezeit ist also die Verzögerung, die ein normales \
          \(KeyNames.name(of: app.hotkey.keyCode)) bekommt.
          """
        : """
          \(KeyNames.name(of: app.hotkey.keyCode)) ist eine Modifier-Taste und tut allein \
          nichts. Sie wird nicht zurückgehalten, die Haltezeit kostet hier keine Latenz.
          """
    }

    private var togglePanel: some View {
        RecessedPanel("Aufnahme umschalten") {
            VStack(alignment: .leading, spacing: Design.Space.lg) {
                HotkeyRecorder(
                    label: KeyNames.name(of: app.toggleShortcut),
                    requiresModifier: true,
                    onArmedChange: app.setRecorderArmed,
                    keyboardID: "toggle.change"
                ) { code, modifiers in
                    guard let shortcut = try? ToggleShortcut(keyCode: code, modifiers: modifiers) else { return }
                    app.rebindToggleShortcut(to: shortcut)
                }
                .keyboardOption("toggle.change", in: .settings(.toggle))
                Text("""
                    Einmal drücken startet die Aufnahme, nochmal drücken fügt den Text ein. \
                    Esc oder × in der Blase bricht ab, ohne etwas einzufügen. Die Aufnahme \
                    läuft ohne Zeitlimit.
                    """)
                    .textStyle(Design.Typography.timestamp)
                    .foregroundStyle(Design.Palette.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .keyboardArea(.settings(.toggle), options: [armRecorder("toggle.change")])
    }

    private var llmCleanupPanel: some View {
        RecessedPanel("Sprachmodell-Bereinigung (Beta)") {
            VStack(alignment: .leading, spacing: Design.Space.lg) {
                FieldCheckbox(
                    isOn: .init(
                        get: { app.llmCleanupEnabled },
                        set: { app.setLLMCleanupEnabled($0) }
                    ),
                    label: "Zweite Taste: Diktat vor dem Einfügen mit Apple Intelligence aufbereiten"
                )
                .keyboardOption("llm.enabled", in: .settings(.llmCleanup))
                Text(llmCleanupExplanation)
                    .textStyle(Design.Typography.timestamp)
                    .foregroundStyle(Design.Palette.textDim)
                    .fixedSize(horizontal: false, vertical: true)

                if app.llmCleanupEnabled {
                    HotkeyRecorder(
                        label: KeyNames.name(of: app.llmHotkey.keyCode),
                        excludedKeyCode: app.hotkey.keyCode,
                        onArmedChange: app.setRecorderArmed,
                        keyboardID: "llm.change"
                    ) { code, _ in
                        app.rebindLLMHotkey(
                            to: HotkeyBinding(
                                keyCode: code,
                                holdThreshold: app.llmHotkey.holdThreshold,
                                replaysShortPress: HotkeyBinding.needsReplay(keyCode: code)
                            )
                        )
                    }
                    .keyboardOption("llm.change", in: .settings(.llmCleanup))
                }
            }
        }
        .keyboardArea(.settings(.llmCleanup), options: llmCleanupOptions)
    }

    private var llmCleanupOptions: [KeyboardOption] {
        var options = [KeyboardOption(id: "llm.enabled") { [app] in app.setLLMCleanupEnabled(!app.llmCleanupEnabled) }]
        if app.llmCleanupEnabled { options.append(armRecorder("llm.change")) }
        return options
    }

    private var llmCleanupExplanation: String {
        """
        Läuft vollständig auf diesem Gerät. Ist Apple Intelligence aus, das Gerät \
        nicht dafür geeignet, oder das Modell noch nicht geladen, wird unverändert \
        (aber weiterhin wörterbuch-korrigiert) eingefügt.
        """
    }

    private var languagePanel: some View {
        RecessedPanel("Sprachmodell") {
            VStack(alignment: .leading, spacing: Design.Space.sm) {
                if app.languages.isEmpty {
                    Text("Noch keine Sprache gemeldet.")
                        .textStyle(Design.Typography.timestamp)
                        .foregroundStyle(Design.Palette.textDim)
                }
                ForEach(app.languages) { choice in
                    languageRow(choice)
                }
                Text("""
                    Erkennung läuft vollständig auf diesem Mac. Eine noch nicht geladene \
                    Sprache zieht das System beim Umschalten nach; der Fortschritt steht in \
                    der Menüleiste.
                    """)
                    .textStyle(Design.Typography.timestamp)
                    .foregroundStyle(Design.Palette.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Design.Space.xs)
            }
        }
        .keyboardArea(.settings(.language), options: app.languages.map { choice in
            KeyboardOption(id: "lang.\(choice.id)") { [app] in app.select(language: choice.locale) }
        })
    }

    private func languageRow(_ choice: RogerApp.LanguageChoice) -> some View {
        let isActive = app.activeLocale.map { choice.locale.matches($0) } == true
        return Button {
            app.select(language: choice.locale)
        } label: {
            HStack(spacing: Design.Space.md) {
                Circle()
                    .fill(isActive ? Design.Palette.accentAmber : Design.Palette.surfaceBorder)
                    .frame(width: Design.Indicator.size, height: Design.Indicator.size)
                Text(choice.name)
                    .textStyle(Design.Typography.body)
                    .foregroundStyle(Design.Palette.textPrimary)
                Spacer()
                EquipmentLabel(choice.isInstalled ? "Geladen" : "Nachladen")
            }
            .padding(.vertical, Design.Space.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardOption("lang.\(choice.id)", in: .settings(.language))
    }

    // MARK: - Microphone

    /// Available input devices are queried each time the settings view is
    /// rendered — cheap, and picks up hot-plugged devices without observers.
    private var microphonePanel: some View {
        let devices = app.availableInputDevices()
        let hasBuiltIn = devices.contains { $0.transport == .builtIn }
        let selection = app.inputDeviceSelection

        return RecessedPanel("Mikrofon") {
            VStack(alignment: .leading, spacing: Design.Space.sm) {
                microphoneRow(
                    id: "mic.auto",
                    label: "Automatisch (System-Standard)",
                    detail: nil,
                    warning: nil,
                    isActive: selection == .automatic,
                    action: { app.selectInputDevice(.automatic) }
                )
                if hasBuiltIn {
                    microphoneRow(
                        id: "mic.builtin",
                        label: "Eingebautes Mikrofon (empfohlen)",
                        detail: nil,
                        warning: nil,
                        isActive: selection == .builtIn,
                        action: { app.selectInputDevice(.builtIn) }
                    )
                }
                ForEach(devices.filter { $0.transport != .builtIn }) { device in
                    microphoneRow(
                        id: "mic.\(device.uid)",
                        label: device.name,
                        detail: transportLabel(for: device),
                        warning: device.transport == .bluetooth ? bluetoothWarning : nil,
                        isActive: selection == .explicit(uid: device.uid),
                        action: { app.selectInputDevice(.explicit(uid: device.uid), label: device.name) }
                    )
                }
                if case .explicit(let uid) = selection,
                   !devices.contains(where: { $0.uid == uid }) {
                    missingDeviceNotice
                }
                if let dropped = app.droppedPinLabel {
                    droppedPinNotice(dropped)
                }
                systemInputHint

                Text(microphoneExplanation)
                    .textStyle(Design.Typography.timestamp)
                    .foregroundStyle(Design.Palette.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Design.Space.xs)

                FieldDivider()
                    .padding(.vertical, Design.Space.xs)

                FieldCheckbox(
                    isOn: .init(
                        get: { app.pausesMusicWhileDictating },
                        set: { app.setPausesMusicWhileDictating($0) }
                    ),
                    label: "Musik während der Aufnahme pausieren"
                )
                .keyboardOption("mic.musicPause", in: .settings(.microphone))
                Text(musicPauseExplanation)
                    .textStyle(Design.Typography.timestamp)
                    .foregroundStyle(Design.Palette.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .keyboardArea(.settings(.microphone), options: microphoneOptions(devices: devices, hasBuiltIn: hasBuiltIn))
    }

    /// The same rows as the panel, in the same order.
    private func microphoneOptions(devices: [InputDevice], hasBuiltIn: Bool) -> [KeyboardOption] {
        var options = [KeyboardOption(id: "mic.auto") { [app] in app.selectInputDevice(.automatic) }]
        if hasBuiltIn {
            options.append(KeyboardOption(id: "mic.builtin") { [app] in app.selectInputDevice(.builtIn) })
        }
        for device in devices where device.transport != .builtIn {
            options.append(KeyboardOption(id: "mic.\(device.uid)") { [app] in
                app.selectInputDevice(.explicit(uid: device.uid), label: device.name)
            })
        }
        options.append(KeyboardOption(id: "mic.musicPause") { [app] in
            app.setPausesMusicWhileDictating(!app.pausesMusicWhileDictating)
        })
        return options
    }

    private func microphoneRow(
        id: String,
        label: String,
        detail: String?,
        warning: String?,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Design.Space.md) {
                Circle()
                    .fill(isActive ? Design.Palette.accentAmber : Design.Palette.surfaceBorder)
                    .frame(width: Design.Indicator.size, height: Design.Indicator.size)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .textStyle(Design.Typography.body)
                        .foregroundStyle(Design.Palette.textPrimary)
                    if let warning {
                        Text(warning)
                            .textStyle(Design.Typography.timestamp)
                            .foregroundStyle(Design.Palette.accentRed)
                    }
                }
                Spacer()
                if let detail {
                    EquipmentLabel(detail)
                }
            }
            .padding(.vertical, Design.Space.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardOption(id, in: .settings(.microphone))
    }

    private func transportLabel(for device: InputDevice) -> String {
        switch device.transport {
        case .builtIn: return "Eingebaut"
        case .wired: return "Kabel"
        case .bluetooth: return "Bluetooth"
        case .continuity: return "iPhone / iPad"
        case .aggregate: return "Aggregat"
        case .virtual: return "Virtuell"
        case .unknown: return "Sonstige"
        }
    }

    /// A pinned device that is not connected has no row to be active on, so
    /// without this the panel looks as if nothing were selected while Roger
    /// records from somewhere else entirely. Named, because a UID tells the user
    /// nothing about which device they once picked.
    private var missingDeviceNotice: some View {
        let missing = app.pinnedInputDeviceLabel ?? "Gewähltes Mikrofon"
        let substitute = app.resolvedInputDevice()
        return Text(
            substitute.map { "\(missing) ist nicht verbunden — Roger nimmt über \($0.device.name) auf. Die Auswahl bleibt erhalten." }
                ?? "\(missing) ist nicht verbunden."
        )
        .textStyle(Design.Typography.timestamp)
        .foregroundStyle(Design.Palette.accentRed)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, Design.Space.xs)
    }

    /// A loopback device was pinned — from the outside that looked like Roger
    /// being deaf, so the panel names the device rather than quietly moving the
    /// setting.
    private func droppedPinNotice(_ label: String) -> some View {
        Text(
            """
            \(label) kann keine Stimme aufnehmen — es gibt nur weiter, was andere \
            Programme abspielen. Roger nimmt wieder über das eingebaute Mikrofon auf.
            """
        )
        .textStyle(Design.Typography.timestamp)
        .foregroundStyle(Design.Palette.accentRed)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, Design.Space.xs)
    }

    /// The effect that looks like Roger's fault and is not: a Bluetooth headset
    /// as the *system* input drops playback to mono the moment any program opens
    /// it — the Sound pane's own level meter is enough. Shown only when Roger
    /// itself records from somewhere else, so it explains rather than accuses.
    @ViewBuilder
    private var systemInputHint: some View {
        if let systemDefault = app.systemDefaultInputDevice(),
           systemDefault.transport == .bluetooth,
           app.resolvedInputDevice()?.device.uid != systemDefault.uid {
            Text(
                """
                Hinweis: Als System-Eingang ist \(systemDefault.name) eingestellt. \
                Sobald irgendein Programm dieses Mikrofon öffnet, schaltet das \
                Headset auf Mono — Roger tut das nicht, es nimmt über das \
                gewählte Gerät oben auf.
                """
            )
            .textStyle(Design.Typography.timestamp)
            .foregroundStyle(Design.Palette.textDim)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Design.Space.xs)
        }
    }

    private var bluetoothWarning: String {
        "Verzögerter Start, verringerte Musik-Qualität, mehr Erkennungsfehler."
    }

    private var microphoneExplanation: String {
        """
        Bluetooth-Kopfhörer schalten beim Aufnehmen auf einen Mono-Modus mit \
        geringer Qualität. Für das Diktat empfehlen wir das eingebaute \
        Mikrofon; die Musik bleibt in voller Qualität auf den Kopfhörern.
        """
    }

    private var musicPauseExplanation: String {
        """
        Beim Drücken geht ein Pause-Befehl an das, was gerade läuft, beim \
        Loslassen ein Play. Ist nichts zu hören, passiert nichts. Erreicht wird, \
        was sich bei der Mediensteuerung von macOS anmeldet — Musik, Spotify, \
        Videos im Browser. Mit Bluetooth-Kopfhörern fällt so der \
        Qualitätswechsel zum Aufnahmestart nicht auf.
        """
    }

    private var modePanel: some View {
        RecessedPanel("Betrieb") {
            VStack(alignment: .leading, spacing: Design.Space.sm) {
                FieldCheckbox(
                    isOn: .init(
                        get: { app.isMenuBarOnly },
                        set: { app.setMenuBarOnly($0) }
                    ),
                    label: "Nur in der Menüleiste"
                )
                .keyboardOption("mode.menuBarOnly", in: .settings(.mode))
                Text(modeExplanation)
                    .textStyle(Design.Typography.timestamp)
                    .foregroundStyle(Design.Palette.textDim)
                    .fixedSize(horizontal: false, vertical: true)

                FieldDivider()
                    .padding(.vertical, Design.Space.xs)

                FieldCheckbox(
                    isOn: .init(
                        get: { app.launchesAtLogin },
                        set: { app.setLaunchesAtLogin($0) }
                    ),
                    label: "Beim Anmelden starten"
                )
                .keyboardOption("mode.login", in: .settings(.mode))
            }
        }
        .keyboardArea(.settings(.mode), options: [
            KeyboardOption(id: "mode.menuBarOnly") { [app] in app.setMenuBarOnly(!app.isMenuBarOnly) },
            KeyboardOption(id: "mode.login") { [app] in app.setLaunchesAtLogin(!app.launchesAtLogin) },
        ])
    }

    /// Describes the state Roger *is* in — not the one the switch leads to.
    private var modeExplanation: String {
        app.isMenuBarOnly
        ? """
          Roger liegt im Hintergrund: kein Dock-Symbol, kein Eintrag im \
          Programmumschalter, kein Fenster beim Start. Die Taste funktioniert \
          trotzdem, und Fenster wie Einstellungen kommen über das \
          Menüleistensymbol. Solange eines offen steht, ist Roger wieder eine \
          gewöhnliche App — sonst bekäme das Fenster keinen Tastaturfokus und \
          ließe sich nicht zurückholen.
          """
        : """
          Roger ist eine gewöhnliche App: Dock-Symbol, Programmumschalter, \
          Hauptfenster beim Start. Für den reinen Hintergrundbetrieb hier \
          einschalten — die Umstellung greift, sobald das letzte Fenster zu ist.
          """
    }

    private var typingSpeedPanel: some View {
        RecessedPanel("Zeitersparnis") {
            VStack(alignment: .leading, spacing: Design.Space.sm) {
                EquipmentLabel("Tippgeschwindigkeit")
                HStack(spacing: Design.Space.sm) {
                    typingSpeedButton("−", by: -Self.typingSpeedStep)
                        .keyboardOption("speed.minus", in: .settings(.typingSpeed))
                    Text(app.typingSpeed.wordsPerMinute.formatted())
                        .textStyle(Design.Typography.readout)
                        .foregroundStyle(Design.Palette.accentAmber)
                        .monospacedDigit()
                        .frame(width: 52)
                    typingSpeedButton("+", by: Self.typingSpeedStep)
                        .keyboardOption("speed.plus", in: .settings(.typingSpeed))
                    Text("Wörter pro Minute")
                        .textStyle(Design.Typography.timestamp)
                        .foregroundStyle(Design.Palette.textDim)
                }
                Text(typingSpeedExplanation)
                    .textStyle(Design.Typography.timestamp)
                    .foregroundStyle(Design.Palette.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Design.Space.xs)
            }
        }
        .keyboardArea(.settings(.typingSpeed), options: [
            KeyboardOption(id: "speed.minus", isEnabled: canChangeTypingSpeed(by: -Self.typingSpeedStep)) {
                changeTypingSpeed(by: -Self.typingSpeedStep)
            },
            KeyboardOption(id: "speed.plus", isEnabled: canChangeTypingSpeed(by: Self.typingSpeedStep)) {
                changeTypingSpeed(by: Self.typingSpeedStep)
            },
        ])
    }

    private func canChangeTypingSpeed(by step: Int) -> Bool {
        TypingSpeed.range.contains(app.typingSpeed.wordsPerMinute + step)
    }

    /// Reads the speed when it runs: the keyboard option is not rebuilt on
    /// every change of the value.
    private func changeTypingSpeed(by step: Int) {
        guard canChangeTypingSpeed(by: step) else { return }
        app.setTypingSpeed(TypingSpeed(wordsPerMinute: app.typingSpeed.wordsPerMinute + step))
    }

    private func typingSpeedButton(_ symbol: String, by step: Int) -> some View {
        let isAvailable = canChangeTypingSpeed(by: step)
        return Button {
            changeTypingSpeed(by: step)
        } label: {
            Text(symbol)
                .textStyle(Design.Typography.label)
                .foregroundStyle(Design.Palette.controlText)
                .frame(width: 30, height: 24)
                .background(Design.Palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                        .strokeBorder(Design.Palette.controlBorder, lineWidth: Design.Border.hairline)
                }
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .opacity(isAvailable ? 1 : Design.Emphasis.disabled)
    }

    private var typingSpeedExplanation: String {
        """
        Grundlage für „Gespart/Woche" im Hauptfenster: die Wörter der \
        laufenden Woche kosten bei dieser Geschwindigkeit eine bestimmte \
        Tippzeit, davon geht ab, wie lange das Diktieren tatsächlich gedauert \
        hat. Gezählt wird Montag bis Sonntag; für Diktate aus der Zeit vor \
        diesem Update gibt es keine gemessene Dauer, sie sind mit einem \
        angenommenen Sprechtempo geschätzt.
        """
    }

    private var filesPanel: some View {
        RecessedPanel("Dateien") {
            VStack(alignment: .leading, spacing: Design.Space.sm) {
                fileRow("Wörterbuch", app.dictionary.fileURL, id: "files.dictionary")
                fileRow("Verlauf", app.history.fileURL, id: "files.history")
                FieldDivider()
                    .padding(.vertical, Design.Space.xs)
                clearHistoryRow
            }
        }
        .keyboardArea(.settings(.files), options: [
            KeyboardOption(id: "files.dictionary") { [app] in
                NSWorkspace.shared.activateFileViewerSelecting([app.dictionary.fileURL])
            },
            KeyboardOption(id: "files.history") { [app] in
                NSWorkspace.shared.activateFileViewerSelecting([app.history.fileURL])
            },
            KeyboardOption(id: "files.clear", isEnabled: !app.history.records.isEmpty) { [app] in
                app.history.clear()
            },
        ])
    }

    /// The log has to be clearable without editing the file. The word count stays
    /// — it is a tally, not a store.
    private var clearHistoryRow: some View {
        HStack(spacing: Design.Space.md) {
            VStack(alignment: .leading, spacing: 2) {
                EquipmentLabel("Verlauf leeren")
                Text("Löscht alle \(app.history.records.count) Einträge. Der Wortzähler bleibt.")
                    .textStyle(Design.Typography.timestamp)
                    .foregroundStyle(Design.Palette.textDim)
            }
            Spacer(minLength: Design.Space.sm)
            Button("Löschen") { app.history.clear() }
                .buttonStyle(GhostButtonStyle(tint: Design.Palette.accentRed))
                .disabled(app.history.records.isEmpty)
                .opacity(app.history.records.isEmpty ? Design.Emphasis.disabled : 1)
                .keyboardOption("files.clear", in: .settings(.files))
        }
    }

    private func fileRow(_ label: String, _ url: URL, id: String) -> some View {
        HStack(spacing: Design.Space.md) {
            EquipmentLabel(label).frame(width: 90, alignment: .leading)
            Text(url.path(percentEncoded: false))
                .textStyle(Design.Typography.timestamp)
                .foregroundStyle(Design.Palette.textDim)
                .truncationMode(.head)
                .lineLimit(1)
            Spacer(minLength: Design.Space.sm)
            Button("Zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                .buttonStyle(GhostButtonStyle())
                .keyboardOption(id, in: .settings(.files))
        }
    }
}
