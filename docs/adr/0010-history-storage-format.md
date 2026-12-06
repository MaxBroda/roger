# 0010. Store history and dictionary as JSON files in Application Support

Status: Accepted

## Context

Roger keeps two kinds of user data: the dictation history (the log with search, re-insert and the saved-time readout) and the dictionary (terms and corrections, see 0011). Both are local only.

The dictionary is meant to be edited by hand in a text editor as well as in the window, and an edit made outside Roger must show up without a relaunch. The history is written after every dictation and must survive app updates whose record type gained fields. Both files can end up unreadable: a typo in a hand edit, a crash of another tool, a decode that a newer field breaks. A file Roger cannot read may still hold months of entries.

## Decision

Both live as JSON files in `~/Library/Application Support/Roger/`: `dictionary.json` and `history.json`. `JSONFile` writes them indented, with sorted keys and ISO 8601 dates, and atomically. Sorted keys also keep a diff of the file quiet.

### Dictionary file

The format is made for hand editing. A `Phrase` is a bare string, not an object. `id`, `created` and `enabled` are optional on read, so `{"written": "Vercel"}` is a complete entry; a term writes no `heard` key at all.

`DirectoryWatcher` watches the folder, not the file. Editors save atomically by replacing the file; a watcher on the file descriptor would lose its target and stay silent. One save fires several events, so the store compares the file's modification date with the date of its own last write and ignores its own writes. A changed file is reloaded and replaces what was in memory.

### History archive

`history.json` holds one `HistoryArchive`: `records`, `lifetimeWords` and `week` (a `WeekTally` of words and spoken seconds since Monday).

- Records are stored newest first and capped at 500, because the whole file is rewritten after every dictation.
- The word total and the week tally are stored, not derived from `records`. The log is capped; the totals are not meant to be. A heavy week can pass 500 dictations, and a tally derived from the retained records would shrink as the week went on. Clearing the log keeps the totals.
- The week tally stores words and seconds, not a finished saving, so a typing speed changed on Friday still applies to Monday. The saving is derived on read.
- The week starts on Monday regardless of the region's first weekday, so the readout does not mean a different week on a machine set to US formats.
- A record from the LLM cleanup path also keeps `rawText`, the transcript before the model touched it. A model can lose content; both versions stay available. The standard path stores `nil`.

### Schema evolution

New fields are optional. A required field added later would fail the decode of every existing file, and the history would start over empty. `DictationRecord.duration` and `HistoryArchive.week` are optional for this reason.

Entries without a duration still count towards the week. Their speech time is estimated from the word count at speaking speed. Zero seconds would credit dictation with their full typing time; dropping them would empty the readout for the week the update lands in. Only that one week can contain such entries. An archive without a tally gets one built from its records.

### Missing, readable, unreadable

`JSONFile.load()` returns one of three cases, so no caller can collapse "missing" and "unreadable" into one:

- Missing: start fresh. Empty history; the dictionary starts from the seed and writes it to disk. No notice.
- Readable: load it. A readable dictionary is not rewritten.
- Unreadable at launch: rename the file to `<name>.unreadable-<yyyy-MM-dd-HHmmss>.json` in the same folder, bytes unchanged, log the path, then start as if it were missing. At launch nothing in memory is worth more than the file.
- Dictionary unreadable while running: keep the last read dictionary, leave the file alone, and reload once it parses again. The user is most likely editing it; moving it would pull it from under the editor. This also absorbs editors that write non-atomically.
- Writing the dictionary while the file on disk is unreadable copies it to a backup first. If no backup can be made, Roger does not write.

The stores expose the outcome as `StoredFileProblem` (`startedFresh`, `savedOver`, `unreadable`). Verlauf and Wörterbuch show a notice above their list that names the file and the backup, says what Roger started from, and offers "Im Finder zeigen" and "Ausblenden". The full behaviour is specified in `openspec/specs/data-files/spec.md`.

## Alternatives

### UserDefaults

No file handling at all. But defaults are not meant to be edited in a text editor, and they are cached: a value changed from outside arrives unreliably. A list of hundreds of entries in a plist is also hard to read by hand.

### Core Data or SQLite

Queries and partial writes would make the cap unnecessary. Neither is editable by hand, both need migrations, and the data is small enough to rewrite in full.

### Derive totals from the records

One source of truth and no tally to keep in sync. Wrong as soon as the cap evicts entries.

### Overwrite or discard an unreadable file

Simplest recovery. It silently destroys the user's data on the first launch after a broken edit or an incompatible update.

## Consequences

- The dictionary can be edited, diffed and versioned as a plain file.
- Every history change rewrites the whole file. The cap keeps that cheap.
- Schema changes must stay additive and optional; a field that is required on read is a data-loss bug.
- `history.json` is not watched. It is not meant to be edited by hand.
- Backup files accumulate, one per problem. The user deletes them.
- Stores take an injected clock, so tests decide the backup name and the week an entry falls into. The history reads it on every append, not once at launch: Roger runs for days, and a launch snapshot would book Monday's dictations into the week that ended on Sunday.
- A tally is only rewritten by the next dictation, so the readout returns zero once the current date has left the counted week. `RogerApp` checks the week hourly and on wake, because a sleep spanning days does not survive a Mac sleeping reliably.
