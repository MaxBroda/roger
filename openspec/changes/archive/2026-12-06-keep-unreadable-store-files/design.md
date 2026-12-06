# Design

## Context

`JSONFile.read()` already returns `nil` for a missing file and throws for an unreadable one. `HistoryStore.init`, `DictionaryStore.init` and `DictionaryStore.reloadFromDisk` collapse both with `try?`. Roger writes with `.atomic`, so its own writes never leave a half-written file. The dictionary folder is watched by `DirectoryWatcher`; the history file is not.

## Goals / Non-Goals

**Goals:**
- A file Roger could not read is never overwritten or deleted without a copy.
- The difference between missing and unreadable is a type, not a convention at each call site.

**Non-Goals:**
- Repairing or partially decoding a broken file.
- Watching `history.json` for outside changes. It is not meant to be edited by hand; that stays as today.
- Keeping more than one backup per problem or cleaning backups up. They are small and rare; the user deletes them.

## Decisions

### `JSONFile` reads into a three-case enum

```swift
public enum JSONFileContents<Payload> { case missing, readable(Payload), unreadable(any Error) }
public func load() -> JSONFileContents<Payload>
public func backUp(renaming: Bool, at: Date) throws -> URL
```

`read() throws -> Payload?` goes away; every caller switches to `load()`. Alternative: keep `read()` and catch at each call site. Rejected, because the `try?` that caused the bug stays one keystroke away.

`backUp(renaming: true)` moves the file (launch). `backUp(renaming: false)` copies it (dictionary edited while unreadable), because the next write replaces the original atomically anyway. Name: `<stem>.unreadable-<yyyy-MM-dd-HHmmss>.json` in the same folder, local time; a second backup in the same second gets `-2`.

### Stores expose a `StoredFileProblem`

```swift
public enum StoredFileProblem: Equatable, Sendable {
    case startedFresh(backup: URL)
    case savedOver(backup: URL)
    case unreadable
}
public private(set) var fileProblem: StoredFileProblem?
public func dismissFileProblem()
```

Lives in RogerCore so the tests can check it; the view only renders it. The two backup cases tell the notice what Roger did after the backup: started from empty or the sample, or wrote the dictionary it had in memory. `HistoryStore` only ever sets `.startedFresh`. `DictionaryStore` sets `.startedFresh` at launch, `.unreadable` from `reloadFromDisk` (cleared on the next readable load), and `.savedOver` when a write needs the copy first.

The store takes the clock it already has (`HistoryStore.now`) or a new injected `now` (`DictionaryStore`) for the backup name, so tests do not depend on the current time.

### Launch moves the file, running keeps it

At launch nothing in memory is worth more than the file, so moving it aside and starting fresh is safe. While running, the user is most likely editing the file in an editor; moving it would pull it from under them. Keeping the last read dictionary and showing the state also covers an editor that writes non-atomically: an intermediate read only sets `.unreadable`, the next watcher event clears it.

### Dictionary at launch starts from the sample

Same as a first launch, and the backup holds the user's version. Alternative: start empty. Rejected, because dictation would then run without any of the corrections the user is used to, and the notice already points to the backup.

### Notice view

One `FileProblemNotice` view in `Sources/Roger/Main/`, placed directly above the list in `TranscriptLogView` and `DictionaryPanelView`. New `FocusArea.fileNotice`, ordered before `.logList` and `.dictionaryList`. The area has no enabled options while no notice is shown, so the existing skip rule removes it from the cycle.

### Logging

`Logger` with category `files`, one `error` line per unreadable file with the decode error and the backup path.

## Risks / Trade-offs

- [The user ignores the notice and the backup accumulates] → Acceptable; one file per problem.
- [Renaming fails, e.g. permissions] → The store then keeps the file, starts in memory only and sets `.unreadable`; it does not write until a write can back up first. Covered by a test with a read-only folder.
- [`HistoryArchive` decoding changes later and old files turn unreadable] → They are now backed up instead of lost; the archive test for older fields stays.

## Migration Plan

None. File format and locations are unchanged.
