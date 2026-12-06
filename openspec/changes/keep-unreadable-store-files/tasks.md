# Tasks

## 1. Three-way read in RogerCore

- [x] 1.1 Add `JSONFileContents` and `JSONFile.load()`, remove `read()`; verify with new `JSONFileTests` for missing, readable and unreadable files
- [x] 1.2 Add `JSONFile.backUp(renaming:at:)` with the `<stem>.unreadable-<yyyy-MM-dd-HHmmss>.json` name and `-2` suffix on collision; verify in `JSONFileTests` that move and copy keep the bytes and the name matches
- [x] 1.3 Add `StoredFileProblem` and the `files` logger; verify `swift build`

## 2. History store

- [x] 2.1 Switch `HistoryStore.init` to `load()`: missing starts empty, unreadable is moved aside and sets `.backedUp`; add `dismissFileProblem()`. Verify with `HistoryStoreTests` for missing (no file written), readable, unreadable (backup bytes equal original, records empty) and appending after a backup (backup unchanged)
- [x] 2.2 Replace the test comment on `lädtEinträgeAusDerZeitVorDerZeitmessung` that describes the old failure; verify the test still passes

## 3. Dictionary store

- [x] 3.1 Inject `now` into `DictionaryStore`; switch `init` to `load()`: missing writes the sample, unreadable is moved aside, starts from the sample and sets `.backedUp`. Verify with new `DictionaryStoreTests` for missing, readable (file not rewritten) and unreadable at launch
- [x] 3.2 Make `reloadFromDisk` keep the dictionary and set `.unreadable` on an unreadable file, and clear the problem on the next readable load; verify with tests for breaking and fixing the file
- [x] 3.3 Copy an unreadable file aside before every write (`upsert`, `remove`, `setEnabled`, `resetToSeed`) and switch the problem to `.backedUp`; verify with a test that edits while unreadable and finds the broken bytes in the backup
- [x] 3.4 When renaming or copying fails, keep the file, set `.unreadable` and skip the write; verify with a read-only folder test

## 4. Notice in the main window

- [x] 4.1 Add `FileProblemNotice` with the texts from the spec, "Im Finder zeigen" and "Ausblenden"; place it above the list in `TranscriptLogView` and `DictionaryPanelView`; verify `swift build`
- [x] 4.2 Add `FocusArea.fileNotice` before `.logList` and `.dictionaryList` with both options; verify that Tab reaches it only while it is shown

## 5. Verification

- [x] 5.1 `swift build` and `swift test` pass
- [x] 5.2 Run `scripts/bundle.sh` (and `scripts/reset-permissions.sh` for an ad-hoc build), then check by hand from the state matrix:
  - broken `history.json` at launch: backup in the folder, empty Verlauf, notice, dictating writes a new file
  - broken `dictionary.json` at launch: backup, sample entries, notice
  - break `dictionary.json` in an editor while running: entries stay, notice; fix it: entries reload, notice gone
  - add an entry while the file is broken: backup appears, notice names it
  - "Ausblenden" and "Im Finder zeigen" by mouse and by keyboard

## Workflow follow-up

- Archive the change as the last commit inside the pull request.
