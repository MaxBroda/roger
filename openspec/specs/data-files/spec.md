# data-files Specification

## Purpose

Defines how Roger keeps its history and dictionary files: what it does with a missing or unreadable file, that it never overwrites a file it could not read without a copy, and how the user learns about it.

State matrix. Surfaces touched: main window (Verlauf, Wörterbuch). The menu bar item, the HUD and the global hotkey are not touched; the last column covers them.

| State | Verlauf | Wörterbuch | Menu bar, HUD, hotkey |
|---|---|---|---|
| Both files missing (first launch) | Empty history, no notice — *Missing history file* | Sample dictionary, written to disk, no notice — *Missing dictionary file* | Dictation works — n/a, unaffected |
| Both files readable | Entries shown, no notice — *Readable history file* | Entries shown, no notice — *Readable dictionary file* | n/a, unaffected |
| History unreadable at launch | Empty history, notice with backup — *Unreadable history file at launch*, *Notice for a backed-up file* | n/a | Dictation works and is logged into the new file — *Dictating after a backup* |
| Dictionary unreadable at launch | n/a | Sample dictionary, notice with backup — *Unreadable dictionary file at launch*, *Notice for a backed-up file* | Dictation uses the sample — n/a, same as first launch |
| Dictionary becomes unreadable while running | n/a | Last read dictionary kept, notice without backup — *Dictionary file breaks while running*, *Notice for an unreadable file* | Dictation keeps using the last read dictionary — *Dictionary file breaks while running* |
| Dictionary fixed while running | n/a | New entries shown, notice gone — *Dictionary file is fixed while running* | Dictation uses the new entries |
| Dictionary edited in the app while its file is unreadable | n/a | Backup made, file written, notice shows the backup — *Editing while the file is unreadable* | n/a, unaffected |
| Notice dismissed | Notice gone until the next problem — *Dismissing the notice* | Same — *Dismissing the notice* | n/a |
| Archive from an older version | Entries shown — *Archive without newer fields* | n/a | n/a |

## Requirements

### Requirement: Missing files start fresh
When the history or dictionary file does not exist, Roger SHALL start with an empty history or the sample dictionary, and SHALL show no notice.

#### Scenario: Missing history file
- **WHEN** Roger launches and `history.json` does not exist
- **THEN** the history is empty, no notice is shown, and the file is created with the first dictation

#### Scenario: Missing dictionary file
- **WHEN** Roger launches and `dictionary.json` does not exist
- **THEN** the dictionary holds the sample entries, they are written to `dictionary.json`, and no notice is shown

### Requirement: Readable files are loaded
When a file can be read, Roger SHALL load its content and SHALL show no notice.

#### Scenario: Readable history file
- **WHEN** Roger launches with a valid `history.json`
- **THEN** its entries, word total and weekly tally are loaded

#### Scenario: Readable dictionary file
- **WHEN** Roger launches with a valid `dictionary.json`
- **THEN** its entries are loaded and the file is not rewritten

#### Scenario: Archive without newer fields
- **WHEN** `history.json` was written by a version without per-entry duration or weekly tally
- **THEN** it is read as readable and its entries are loaded

### Requirement: Unreadable files are backed up at launch
When a file exists but cannot be read at launch, Roger SHALL rename it to `<name>.unreadable-<yyyy-MM-dd-HHmmss>.json` in the same folder, log the path, and then start as with a missing file.

#### Scenario: Unreadable history file at launch
- **WHEN** Roger launches and `history.json` contains invalid JSON
- **THEN** the file is renamed to `history.unreadable-<date-time>.json` with its bytes unchanged, and the history starts empty

#### Scenario: Unreadable dictionary file at launch
- **WHEN** Roger launches and `dictionary.json` contains invalid JSON
- **THEN** the file is renamed to `dictionary.unreadable-<date-time>.json` with its bytes unchanged, and the dictionary starts from the sample

#### Scenario: Dictating after a backup
- **WHEN** the history file was backed up at launch and the user dictates
- **THEN** a new `history.json` is written and the backup stays untouched

### Requirement: Unreadable dictionary while running is not touched
When the dictionary file becomes unreadable while Roger runs, Roger SHALL keep the dictionary it last read, SHALL leave the file as it is, and SHALL load the file again once it is readable.

#### Scenario: Dictionary file breaks while running
- **WHEN** the dictionary file is changed outside Roger into invalid JSON, or the user presses "Neu laden" on such a file
- **THEN** the dictionary in the window and in dictation stays as last read, and the file is not renamed or written

#### Scenario: Dictionary file is fixed while running
- **WHEN** the unreadable dictionary file becomes valid JSON again
- **THEN** its entries are loaded and the notice disappears

### Requirement: No write over an unreadable file
Roger SHALL NOT write the dictionary file while its content on disk is unreadable without first copying it to a backup as named above.

#### Scenario: Editing while the file is unreadable
- **WHEN** the dictionary file is unreadable and the user adds, changes, deletes or toggles an entry, or resets to the sample
- **THEN** the unreadable file is copied to `dictionary.unreadable-<date-time>.json` first, then the dictionary is written, and the notice shows the backup

### Requirement: Notice for an unreadable file
Verlauf and Wörterbuch SHALL show a notice above their list while their file could not be read. It SHALL name the file, the backup if one was made, and what Roger started from, and SHALL offer "Im Finder zeigen" and "Ausblenden".

#### Scenario: Notice for a backed-up file
- **WHEN** a file was backed up
- **THEN** the tab shows that the file could not be read, the backup's file name, and that Roger started with an empty history or the sample dictionary; "Im Finder zeigen" selects the backup in Finder

#### Scenario: Notice for an unreadable file
- **WHEN** the dictionary file is unreadable while running and no backup was made
- **THEN** Wörterbuch shows that the file contains an error and Roger keeps the last read state; "Im Finder zeigen" selects `dictionary.json`

#### Scenario: Dismissing the notice
- **WHEN** the user presses "Ausblenden"
- **THEN** the notice disappears and comes back only for a new problem
