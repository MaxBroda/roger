/// One stop of the Tab order in the main window.
enum FocusArea: Hashable, Sendable {
    case search, controlHead, fileNotice, logList
    case entryKind, entryHeard, entryWritten, entryButtons, dictionaryList, dictionaryFile
    case settings(SettingsPanel)

    /// The single place that defines the order. Whether an area counts at a
    /// given moment is up to the areas that are on screen.
    static func order(for tab: MainWindowTab) -> [FocusArea] {
        switch tab {
        case .log:
            [.search, .controlHead, .fileNotice, .logList]
        case .dictionary:
            [.search, .controlHead, .entryKind, .entryHeard, .entryWritten, .entryButtons, .fileNotice, .dictionaryList, .dictionaryFile]
        case .settings:
            SettingsPanel.allCases.map(FocusArea.settings)
        }
    }
}

enum SettingsPanel: CaseIterable, Hashable, Sendable {
    case pushToTalk, toggle, llmCleanup, language, microphone, mode, typingSpeed, files
}
