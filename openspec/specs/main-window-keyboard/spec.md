# main-window-keyboard Specification

## Purpose

Defines how the main window is used without a mouse: tab shortcuts, the focus order of the areas on each tab, the option cursor inside an area, the confirm keys and the focus highlight. It builds on the tabs defined in `main-window`.

State matrix. Surfaces touched: main window on Verlauf and Wörterbuch, main window on Einstellungen, app menu (Fenster). The HUD and the global hotkeys are not touched by this change; the last rows cover them.

| State | Main window: Verlauf / Wörterbuch | Main window: Einstellungen | App menu: Fenster › Verlauf / Wörterbuch / Einstellungen |
|---|---|---|---|
| Window closed | n/a, no window to navigate | n/a | Entries disabled — *Tab shortcuts need the key main window* |
| Window key, opened or clicked with the mouse | No highlight; Tab starts keyboard navigation at the first area — *Highlight only while using the keyboard*, *Tab moves through the areas* | Same as left | ⌘1 to ⌘3 switch the tab — *Switching tabs with ⌘1 to ⌘3* |
| Keyboard navigation, area focused | Tab and Shift-Tab move and wrap, arrows move the cursor, Enter and Space trigger — *Tab moves through the areas*, *Shift-Tab moves backwards*, *Focus wraps around*, *Arrow keys move the option cursor*, *Enter and Space trigger the option* | Same, plus the panel scrolls into view — *Focused panel scrolls into view* | ⌘1 to ⌘3 switch the tab, focus on its first area — *Focus after a tab shortcut* |
| Text field focused (search, dictionary entry) | Arrows, Space and Enter act on the text as before; Tab leaves the field — *Text fields keep their keys* | n/a, no text fields on this tab | ⌘1 to ⌘3 switch the tab, the query stays — *Query survives a tab shortcut* |
| List focused | Up and down scroll, no entry selected, Enter and Space do nothing — *Lists scroll with the arrow keys* | n/a, no list on this tab | ⌘1 to ⌘3 switch the tab |
| Option disabled or area without options | Disabled options are skipped; an area without enabled options is skipped by Tab — *Disabled options are skipped*, *Areas without enabled options are skipped* | Same as left, e.g. "Löschen" with an empty history, "−" at the lowest typing speed | n/a |
| Options change while the cursor is on them | Cursor stays on the same option if it still exists, otherwise on the nearest enabled one — *Options change under the cursor* | Same as left, e.g. a microphone is unplugged, the LLM key recorder appears | n/a |
| Hotkey recorder armed | n/a, recorders exist only on Einstellungen | Recorder keeps Tab, arrows, Enter and Space — *Armed recorder keeps its keys* | ⌘1 to ⌘3 disarm the recorder, bind nothing and switch the tab — *Tab shortcut disarms the recorder* |
| Another Roger window is key (onboarding) | n/a, the main window gets no keys | n/a | Entries disabled — *Tab shortcuts need the key main window* |
| Main window behind another app | n/a, keys go to the other app | n/a | n/a, the app menu belongs to the front app |
| macOS "Keyboard navigation" turned off | Tab still moves through all areas — *Independent of the system keyboard setting* | Same as left | n/a, menu shortcuts do not depend on it |
| Push-to-talk bound to an arrow key | Arrow presses reach the window after the hold threshold, as a short press does in any app — *Arrow key as push-to-talk key* | Same as left | n/a |
| Recording or transcribing | Keyboard navigation does not affect the dictation; "Stopp" in the control head can be triggered with Enter — *Dictation is independent of keyboard navigation* | Same, no control head on this tab | Tab switch does not affect the dictation |
| Any state: HUD, global hotkeys | n/a, not touched; covered by *Dictation is independent of keyboard navigation* | n/a | n/a |

## Requirements

### Requirement: Switching tabs with ⌘1 to ⌘3
⌘1, ⌘2 and ⌘3 SHALL make Verlauf, Wörterbuch and Einstellungen active. The shortcuts SHALL be listed as entries in the Fenster menu, below the Roger entry.

#### Scenario: Switching tabs with ⌘1 to ⌘3
- **WHEN** the main window is key and the user presses ⌘2
- **THEN** Wörterbuch becomes active, as if its tab had been clicked

#### Scenario: Shortcuts are listed in the menu
- **WHEN** the user opens the Fenster menu
- **THEN** it shows Verlauf ⌘1, Wörterbuch ⌘2 and Einstellungen ⌘3

#### Scenario: Shortcut for the active tab
- **WHEN** Verlauf is active and the user presses ⌘1
- **THEN** Verlauf stays active and focus moves to its first area

#### Scenario: Query survives a tab shortcut
- **WHEN** a query is typed on Verlauf and the user presses ⌘3 and then ⌘2
- **THEN** Wörterbuch is filtered by the same query

### Requirement: Tab shortcuts need the key main window
The tab entries in the Fenster menu SHALL be disabled while the main window is closed or another window is key. They SHALL NOT open the main window.

#### Scenario: Tab shortcuts need the key main window
- **WHEN** the main window is closed, or the onboarding window is key, and the user presses ⌘1
- **THEN** nothing happens and the menu entries are shown disabled

### Requirement: Focus order of the areas
Each tab SHALL have a fixed order of focusable areas. Verlauf: search field, control head, file notice, list. Wörterbuch: search field, control head, entry kind, entry text fields, form buttons, file notice, list, file actions. The file notice is an area only while it is shown. Einstellungen: one area per settings panel, in panel order. Each text field SHALL be an area of its own.

#### Scenario: Tab moves through the areas
- **WHEN** an area is focused and the user presses Tab
- **THEN** focus moves to the next area of the active tab in the order above

#### Scenario: Shift-Tab moves backwards
- **WHEN** an area is focused and the user presses Shift-Tab
- **THEN** focus moves to the previous area

#### Scenario: Focus wraps around
- **WHEN** the last area of a tab is focused and the user presses Tab
- **THEN** focus moves to the first area; Shift-Tab on the first area moves to the last

#### Scenario: Correction adds a field
- **WHEN** the entry kind on Wörterbuch is Korrektur
- **THEN** the "Gehört" field is an area before the "Geschrieben" field; with Begriff it is not in the order

#### Scenario: File notice joins the order
- **WHEN** the file notice is shown on Verlauf or Wörterbuch
- **THEN** it is an area directly before the list, and its options are "Im Finder zeigen" and "Ausblenden"

### Requirement: Areas without enabled options are skipped
Tab and Shift-Tab SHALL skip an area that has no enabled option at that moment.

#### Scenario: Areas without enabled options are skipped
- **WHEN** the dictionary form has no valid entry, so "Hinzufügen" is disabled and "Abbrechen" is hidden, and the user presses Tab in the "Geschrieben" field
- **THEN** focus moves to the list, not to the form buttons

#### Scenario: Entry kind locked while editing
- **WHEN** an existing dictionary entry is being edited, so the entry kind cannot be changed
- **THEN** Tab skips the entry kind area

### Requirement: Focus after a tab shortcut
After ⌘1 to ⌘3, focus SHALL move to the first area of the tab that became active.

#### Scenario: Focus after a tab shortcut
- **WHEN** the user presses ⌘3
- **THEN** the Push-to-Talk panel is focused and highlighted

#### Scenario: Search field takes focus
- **WHEN** the user presses ⌘1
- **THEN** the search field is focused and typing goes into it

### Requirement: Arrow keys move the option cursor
Inside a focused area, the arrow keys SHALL move an option cursor through the area's options in reading order: up and left backwards, down and right forwards. The cursor SHALL stop at the first and last option. Moving the cursor SHALL NOT change any setting.

#### Scenario: Arrow keys move the option cursor
- **WHEN** the Mikrofon panel is focused and the user presses down twice
- **THEN** the cursor is on the third microphone row and the selected microphone is unchanged

#### Scenario: Cursor stops at the ends
- **WHEN** the cursor is on the last option of an area and the user presses down or right
- **THEN** the cursor stays on that option

#### Scenario: Cursor starts on the first option
- **WHEN** an area gains focus by Tab, Shift-Tab or a tab shortcut
- **THEN** the cursor is on its first enabled option

### Requirement: Enter and Space trigger the option
Enter and Space SHALL trigger the option under the cursor exactly as a click on it does.

#### Scenario: Enter and Space trigger the option
- **WHEN** the cursor is on a microphone row and the user presses Enter
- **THEN** that microphone is selected, the same as after a click

#### Scenario: Space toggles a checkbox
- **WHEN** the cursor is on "Nur in der Menüleiste" and the user presses Space
- **THEN** the checkbox toggles and the mode changes as after a click

#### Scenario: Enter arms the recorder
- **WHEN** the cursor is on "Ändern" in the Push-to-Talk panel and the user presses Enter
- **THEN** the recorder is armed and waits for a key, also if Enter is held until it repeats

#### Scenario: Destructive option
- **WHEN** the cursor is on "Löschen" in the Dateien panel and the user presses Enter
- **THEN** the history is cleared exactly as after a click, without an extra confirmation

### Requirement: Disabled options are skipped
The option cursor SHALL skip disabled options.

#### Scenario: Disabled options are skipped
- **WHEN** the typing speed is at its lowest value and the Zeitersparnis panel gains focus
- **THEN** the cursor starts on "+", and left does not move it to the disabled "−"

#### Scenario: Recording state in the control head
- **WHEN** no recording runs and the control head is focused
- **THEN** the cursor is on "Aufnahme" and "Stopp" cannot be reached until a recording runs

### Requirement: Options change under the cursor
When the options of a focused area change, the cursor SHALL stay on the same option if it still exists and is enabled, and otherwise move to the nearest enabled option.

#### Scenario: Options change under the cursor
- **WHEN** the cursor is on a USB microphone row and that microphone is unplugged
- **THEN** the cursor moves to the nearest remaining row and nothing gets selected

#### Scenario: Option becomes disabled
- **WHEN** the cursor is on "Aufnahme" and a recording starts
- **THEN** the cursor moves to "Stopp"

### Requirement: Text fields keep their keys
In a focused text field, the arrow keys, Space and Enter SHALL act on the text as before. Tab and Shift-Tab SHALL leave the field.

#### Scenario: Text fields keep their keys
- **WHEN** the search field is focused and the user presses left, Space or Enter
- **THEN** the cursor in the text moves, a space is typed, or nothing happens, as before

#### Scenario: Enter in a dictionary field
- **WHEN** the "Geschrieben" field is focused with a valid entry and the user presses Enter
- **THEN** the entry is added, as before

#### Scenario: Tab leaves a text field
- **WHEN** the search field is focused and the user presses Tab
- **THEN** focus moves to the control head and the query stays

### Requirement: Lists scroll with the arrow keys
The lists on Verlauf and Wörterbuch SHALL each be one area. While focused, up and down SHALL scroll the list; no entry SHALL be selected, and Enter and Space SHALL do nothing.

#### Scenario: Lists scroll with the arrow keys
- **WHEN** the Verlauf list is focused and the user holds down
- **THEN** the list scrolls down and no entry is highlighted

#### Scenario: Selected log text does not keep the keys
- **WHEN** the user selects text in a Verlauf entry, presses Shift-Tab to focus the list and presses down
- **THEN** the list scrolls; the selected text no longer receives the arrow keys

#### Scenario: Empty list
- **WHEN** the list shows its empty hint ("Noch nichts diktiert" or "Kein Eintrag passt zur Suche")
- **THEN** Tab skips the list

### Requirement: Focus highlight
The focused area SHALL show an amber highlight, and the option under the cursor a second amber mark. The highlight SHALL show only while the keyboard is being used: it appears with Tab, Shift-Tab, an arrow key or ⌘1 to ⌘3 and disappears on a mouse click in the window.

#### Scenario: Focus highlight
- **WHEN** the user presses Tab
- **THEN** the focused area shows the amber highlight and its first option the cursor mark

#### Scenario: Highlight only while using the keyboard
- **WHEN** the window is open after a mouse click and the user has pressed no navigation key
- **THEN** no area highlight is shown; a focused text field keeps its usual amber border

#### Scenario: Cursor on a segmented switch
- **WHEN** the entry kind on Wörterbuch is focused and the cursor is on the segment that is not active
- **THEN** that segment shows an amber tint and frame that set it apart from the active segment

#### Scenario: Mouse click ends keyboard navigation
- **WHEN** an area is highlighted and the user clicks anywhere in the window
- **THEN** the highlight disappears and the click acts as before

### Requirement: Focused panel scrolls into view
On Einstellungen, a panel that gains focus SHALL scroll into view if it is not fully visible.

#### Scenario: Focused panel scrolls into view
- **WHEN** the window has its minimum size and the user tabs to the Dateien panel
- **THEN** the settings scroll so that the panel is visible

#### Scenario: Cursor stays visible
- **WHEN** the Mikrofon panel is taller than the visible area and the user moves the cursor to "Musik während der Aufnahme pausieren"
- **THEN** the settings scroll so that the option under the cursor is visible

### Requirement: Armed recorder keeps its keys
While a hotkey recorder is armed, every key press SHALL go to the recorder as before, including Tab, the arrow keys, Enter and Space, with the exception of ⌘1 to ⌘3.

#### Scenario: Armed recorder keeps its keys
- **WHEN** the Push-to-Talk recorder is armed and the user presses Tab
- **THEN** the recorder handles Tab as before (rejects it as a typing key) and focus does not move

#### Scenario: Tab shortcut disarms the recorder
- **WHEN** the toggle shortcut recorder is armed and the user presses ⌘1
- **THEN** the recorder disarms without binding a key, the toggle shortcut stays unchanged, and Verlauf becomes active

### Requirement: Independent of the system keyboard setting
Keyboard navigation SHALL work the same whether the macOS setting "Keyboard navigation" is on or off, and SHALL NOT show the system's blue focus ring.

#### Scenario: Independent of the system keyboard setting
- **WHEN** "Keyboard navigation" is off in System Settings and the user presses Tab on Einstellungen
- **THEN** focus moves through all settings panels with the amber highlight

#### Scenario: Setting turned on
- **WHEN** "Keyboard navigation" is on
- **THEN** Tab follows the same order and no blue focus ring appears

### Requirement: Arrow key as push-to-talk key
If the push-to-talk key is an arrow key, a short press of it SHALL reach the window after the hold threshold, as it reaches any other app, and SHALL then move the cursor or scroll.

#### Scenario: Arrow key as push-to-talk key
- **WHEN** push-to-talk is bound to the down arrow and the user taps it with the Mikrofon panel focused
- **THEN** the cursor moves one row down after the hold threshold, and holding it starts a dictation as before

### Requirement: Dictation is independent of keyboard navigation
Keyboard navigation and tab shortcuts SHALL NOT interrupt a dictation. Triggering "Aufnahme" or "Stopp" by keyboard SHALL behave as the click does.

#### Scenario: Dictation is independent of keyboard navigation
- **WHEN** a dictation is recording or transcribing and the user tabs or presses ⌘1 to ⌘3
- **THEN** the dictation completes and is injected as usual, and the HUD behaves as before

#### Scenario: Stop by keyboard
- **WHEN** a recording started with "Aufnahme" runs, the control head is focused and the user presses Enter on "Stopp"
- **THEN** the recording ends as after a click on "Stopp"
