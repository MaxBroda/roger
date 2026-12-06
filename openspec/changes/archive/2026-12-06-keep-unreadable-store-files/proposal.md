# Proposal

Change issue: [MaxBroda/roger#61](https://github.com/MaxBroda/roger/issues/61)

## Why

Roger cannot tell a missing history or dictionary file from one it cannot read, so it treats a broken file as missing and overwrites it. A single JSON typo in a hand-edited `dictionary.json` replaces the dictionary with the sample at launch; a broken `history.json` is replaced by an empty log on the next dictation. Both happen without a trace.

## What Changes

- Reading the history or dictionary file has three outcomes: missing, readable, unreadable.
- Missing: unchanged. History starts empty, the dictionary starts from the sample and writes it to disk.
- Unreadable at launch: Roger renames the file to `<name>.unreadable-<date-time>.json` next to it, logs it, and starts as if the file were missing. Nothing is overwritten without a copy.
- Unreadable while running (dictionary only, via the file watcher or "Neu laden"): Roger keeps the dictionary it has in memory and does not touch the file. The next successful read clears the state. If the user changes the dictionary in the app while the file is unreadable, Roger backs the file up first, then writes.
- The Verlauf and Wörterbuch tabs show a notice when their file could not be read: which file, where the backup is, and what Roger started from. Buttons "Im Finder zeigen" and "Ausblenden". The notice is reachable with the keyboard.
- Archives written before the duration and week fields still load.

## Capabilities

### New Capabilities

- `data-files`: how Roger reads and writes its history and dictionary files, what happens when a file is missing or unreadable, and how the user learns about it.

### Modified Capabilities

- `main-window-keyboard`: the focus order of Verlauf and Wörterbuch gains the file notice as an area while it is shown.

## Out of Scope

None.

## Impact

- `Sources/RogerCore/Support/AppFiles.swift`: `JSONFile` gains a three-way read and a backup operation.
- `Sources/RogerCore/History/HistoryStore.swift`, `Sources/RogerCore/Dictionary/DictionaryStore.swift`: use them and expose the file problem.
- `Sources/Roger/Main/`: new notice view, `TranscriptLogView`, `DictionaryPanelView`, `FocusArea`.
- Tests: `HistoryStoreTests`, new `DictionaryStoreTests` and `JSONFileTests`.
- No change to preferences, the HUD, the menu bar item or the global hotkeys. File format unchanged.
