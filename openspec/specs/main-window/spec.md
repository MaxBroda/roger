# main-window Specification

## Purpose

Defines how the main window is laid out and navigated: its three tabs, what each tab shows, and which entry point opens the window on which tab.

State matrix. Surfaces touched: main window, app menu (⌘,), menu bar item. The HUD and the global hotkey are not touched by this change; the last row covers them.

| State | Main window | App menu ⌘, / Einstellungen … | Menu bar item |
|---|---|---|---|
| Window closed | Opens on Verlauf via launch, Dock, ⌘0 — *Other entry points open Verlauf* | Opens window on Einstellungen — *Settings shortcut opens a closed window* | "Einstellungen …" opens on Einstellungen, "Roger öffnen" on Verlauf — *Menu bar settings entry*, *Roger öffnen from the menu bar* |
| Window open on Verlauf | Search and control head visible — *Verlauf tab layout* | Switches to Einstellungen, window comes front — *Settings shortcut switches an open window* | "Einstellungen …" switches to Einstellungen — *Menu bar settings entry* |
| Window open on Wörterbuch | Search and control head visible, query kept from Verlauf — *Wörterbuch tab layout*, *Query is shared between Verlauf and Wörterbuch* | Switches to Einstellungen — *Settings shortcut switches an open window* | "Roger öffnen" switches to Verlauf — *Roger öffnen from the menu bar* |
| Window open on Einstellungen | Search and control head hidden, settings scroll — *Einstellungen tab layout*, *Settings scroll at minimum size* | Stays on Einstellungen, window comes front — *Settings shortcut on the settings tab* | "Roger öffnen" switches to Verlauf — *Roger öffnen from the menu bar* |
| Window open, Roger in background or window behind other apps | Comes front on the requested tab | Not reachable (menu belongs to the front app) — n/a, app menu only works while Roger is active | Brings Roger and the window front on the requested tab — *Window behind other apps* |
| Menu bar only mode on | Window open → Dock icon shown; closed → hidden — *Menu bar only mode with the settings tab* | Same as above, once a window has made Roger active | Main path into settings in this mode — *Menu bar only mode with the settings tab* |
| Menu bar only mode switched in the settings tab | Takes effect when the main window closes, as before — *Switching menu bar only mode in the tab* | n/a, no shortcut involved | n/a, the switch happens in the window |
| Onboarding not complete | Settings reachable and usable as before — *Settings before onboarding is complete*; after onboarding the window opens on Verlauf — *Other entry points open Verlauf* | Opens window on Einstellungen | Same as app menu |
| Hotkey recorder armed, tab switched | Recorder disarms, no key bound — *Leaving the settings tab disarms the recorder* | n/a, the recorder swallows key presses while armed, as before | n/a |
| Recording or transcribing in progress | Tab switches do not affect the dictation; control head reflects it on Verlauf and Wörterbuch — *Dictation is independent of the tab* | Opens settings without interrupting the dictation — *Dictation is independent of the tab* | n/a, menu bar status is unchanged by this change |
| Any state: HUD, global hotkey | n/a, not touched by this change; covered by *Dictation is independent of the tab* | n/a | n/a |

## Requirements

### Requirement: Tab row below the title bar
The main window SHALL show a row with three tabs, in this order: Verlauf, Wörterbuch, Einstellungen, directly below its title bar. Exactly one tab SHALL be active, and the row SHALL stay in the same position on every tab.

#### Scenario: Tabs are shown
- **WHEN** the main window is open
- **THEN** the row below the title bar shows Verlauf, Wörterbuch and Einstellungen, with the active tab highlighted

#### Scenario: Clicking a tab
- **WHEN** the user clicks a tab that is not active
- **THEN** that tab becomes active and its content replaces the previous one, without the tab row moving

### Requirement: Search field on Verlauf and Wörterbuch only
The search field SHALL sit at the right end of the tab row on Verlauf and Wörterbuch and SHALL be hidden on Einstellungen. Hiding it SHALL NOT change the height of the tab row.

#### Scenario: Verlauf tab layout
- **WHEN** Verlauf is active
- **THEN** the search field shows at the right end of the tab row with the placeholder "Verlauf durchsuchen"

#### Scenario: Wörterbuch tab layout
- **WHEN** Wörterbuch is active
- **THEN** the search field shows at the right end of the tab row with the placeholder "Wörterbuch durchsuchen"

#### Scenario: Einstellungen tab layout
- **WHEN** Einstellungen is active
- **THEN** no search field is shown and the tab row keeps its height

### Requirement: Query is shared between Verlauf and Wörterbuch
The search query SHALL be shared between Verlauf and Wörterbuch and SHALL survive a visit to Einstellungen while the window stays open.

#### Scenario: Query is shared between Verlauf and Wörterbuch
- **WHEN** the user types a query on Verlauf and switches to Wörterbuch
- **THEN** the dictionary is filtered by the same query

#### Scenario: Query survives the settings tab
- **WHEN** a query is set, the user switches to Einstellungen and back to Verlauf
- **THEN** the query and its filter are still applied

### Requirement: Control head on Verlauf and Wörterbuch only
The control head (level meter, status and readouts) SHALL show below the tab row on Verlauf and Wörterbuch and SHALL be hidden on Einstellungen.

#### Scenario: Control head on content tabs
- **WHEN** Verlauf or Wörterbuch is active
- **THEN** the control head shows between the tab row and the tab content

#### Scenario: Control head hidden on settings
- **WHEN** Einstellungen is active
- **THEN** the control head is not shown and the settings start directly below the tab row

### Requirement: Settings tab offers the existing settings
The Einstellungen tab SHALL offer exactly the settings the former settings window offered, in the same order and with the same behaviour, plus the toggle shortcut directly after Push-to-Talk. Like the other tabs, it SHALL use the full width and height of the content area and scroll inside the tab when it does not fit.

#### Scenario: Same settings as before
- **WHEN** Einstellungen is active
- **THEN** it shows Push-to-Talk, toggle shortcut, LLM cleanup, language, microphone, operation mode, typing speed and files, and each setting changes and persists as it did in the settings window

#### Scenario: Settings use the full window width
- **WHEN** Einstellungen is active and the window is resized
- **THEN** the settings panels span the full content width, aligned with the edges of the tab row, as the content of Verlauf and Wörterbuch does

#### Scenario: Settings scroll at minimum size
- **WHEN** the main window has its minimum size and Einstellungen is active
- **THEN** all settings are reachable by scrolling inside the tab, and none is cut off horizontally

#### Scenario: Settings before onboarding is complete
- **WHEN** onboarding is not complete and the user opens Einstellungen
- **THEN** the settings show and can be changed as they could in the settings window

### Requirement: No separate settings window
Roger SHALL NOT open a separate settings window from any entry point.

#### Scenario: Settings entry points
- **WHEN** the user triggers ⌘, or "Einstellungen …" in the app menu or the menu bar item
- **THEN** no window other than the main window opens

### Requirement: Settings entry points open the settings tab
⌘, and "Einstellungen …" in the app menu and in the menu bar item SHALL bring the main window to the front with Einstellungen active, whether the window was closed, open on another tab or behind other apps.

#### Scenario: Settings shortcut opens a closed window
- **WHEN** the main window is closed and the user presses ⌘,
- **THEN** the main window opens with Einstellungen active

#### Scenario: Settings shortcut switches an open window
- **WHEN** the main window is open on Verlauf or Wörterbuch and the user presses ⌘,
- **THEN** Einstellungen becomes active and the window comes to the front

#### Scenario: Settings shortcut on the settings tab
- **WHEN** Einstellungen is already active and the user presses ⌘,
- **THEN** Einstellungen stays active and the window comes to the front

#### Scenario: Menu bar settings entry
- **WHEN** the user chooses "Einstellungen …" in the menu bar item, from any window state
- **THEN** the main window comes to the front with Einstellungen active

#### Scenario: Window behind other apps
- **WHEN** the main window is open behind another app and the user chooses an entry point in the menu bar item
- **THEN** Roger becomes active and the main window comes to the front on the tab that entry point names

### Requirement: Other entry points open Verlauf
"Roger öffnen" in the menu bar item, Fenster › Roger (⌘0), a click on the Dock icon that reopens the window, the window shown at launch and the window shown after onboarding SHALL open the main window with Verlauf active.

#### Scenario: Other entry points open Verlauf
- **WHEN** the main window opens at launch, after onboarding, via ⌘0 or via the Dock icon
- **THEN** Verlauf is active

#### Scenario: Roger öffnen from the menu bar
- **WHEN** the user chooses "Roger öffnen" in the menu bar item while the window is closed or open on another tab
- **THEN** the main window comes to the front with Verlauf active

#### Scenario: Reopen after closing on the settings tab
- **WHEN** the user closes the window while Einstellungen is active and reopens it via the Dock icon
- **THEN** Verlauf is active

### Requirement: Menu bar only mode with one window
In menu bar only mode, Roger SHALL behave like a regular app exactly while the main window is open, regardless of the active tab, and return to the background when it closes.

#### Scenario: Menu bar only mode with the settings tab
- **WHEN** menu bar only mode is on and the user opens Einstellungen from the menu bar item
- **THEN** the Dock icon appears and the window takes keyboard focus; after closing the window the Dock icon disappears

#### Scenario: Switching menu bar only mode in the tab
- **WHEN** the user turns menu bar only mode on in the Einstellungen tab
- **THEN** Roger stays a regular app while the main window is open and goes to the background once it closes

### Requirement: Tab changes do not disturb running work
Switching tabs SHALL NOT interrupt a dictation, and leaving Einstellungen SHALL disarm an armed hotkey recorder without binding a key.

#### Scenario: Dictation is independent of the tab
- **WHEN** a dictation is recording or transcribing and the user switches tabs or opens settings via ⌘,
- **THEN** the dictation completes and is injected as usual, and the HUD behaves as before

#### Scenario: Leaving the settings tab disarms the recorder
- **WHEN** the hotkey recorder is armed and the user clicks another tab
- **THEN** the recorder disarms and the push-to-talk key stays unchanged
