enum FocusArea: Hashable, Sendable {
    case search, controlHead, fileNotice, logList
    case entryKind, entryHeard, entryWritten, entryButtons, dictionaryList, dictionaryFile
    case settings(SettingsPanel)

    /// The only definition of the order; which areas count is up to the views on screen.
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
