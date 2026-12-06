# 0004. Run the main window's keyboard focus ourselves

Status: Accepted

## Context

The main window has to be usable without a mouse: tab shortcuts, a Tab order through the areas of each tab, an option cursor inside an area, Enter and Space to trigger an option.

AppKit's key view loop does not deliver this. The controls are SwiftUI buttons with Roger's own styles, and the key view loop skips them unless "Keyboard navigation" is turned on in System Settings. A focused text field keeps Tab to itself. Where the loop does work it draws the system's blue focus ring, which the design does not use. Selectable log text can become first responder without being a place the user navigated to, and then holds on to the arrow keys.

The settings tab also contains hotkey recorders, which must receive every key while armed, including Tab, the arrows and Enter.

## Decision

`KeyboardNavigationMonitor` installs a local `NSEvent` monitor for key-down and mouse-down in the main window and runs Roger's own focus order from there.

- Tab and Shift-Tab move focus between areas. If a non-text-field area takes focus while an `NSText` is first responder, the monitor clears the first responder, so selected log text does not keep the keys of the area that now has focus.
- Arrows, Enter and Space go to the focused area. A text field declines them, and so does a window without focus; AppKit then handles them as usual. Chords with Command, Control or Option, and Shift with anything but Tab, pass through.
- A repeated Enter is swallowed: a held Enter would otherwise start and stop a recording in turn.
- A mouse click ends keyboard navigation and hides the highlight. A focused text field keeps its focus, since the click may have been inside it.

`MainWindowNavigation` holds the state: the active tab, the focused area, the option cursor and whether the keyboard is in use. It lives in `MainWindowController`, not in the view, because the window and its view tree are dropped on close (ADR 0012) and the entry points pick the tab before the view exists.

`FocusArea.order(for:)` is the single place that defines the order of each tab. Whether an area counts at a given moment is up to the views on screen: each registers its content through the `keyboardArea`, `keyboardScrollArea` and `FieldTextField` modifiers as options, a scrolling list, or a text field that keeps its own keys. Registration is written while views update, so it is excluded from observation. Option actions read state when they run, because they are re-registered only when ids or enabled flags change.

The rules are pure types in `RogerCore/Navigation`, tested without a window. `FocusCycle` walks the fixed order over the currently available areas and wraps at both ends. `OptionCursor` moves through enabled options and stops at the ends. Moving it never triggers anything. When options change, it stays on the same option or lands on the nearest enabled one, so a vanished microphone row does not throw it back to the top.

Lists are one area each and scroll with the arrow keys instead of selecting entries. The highlight is Roger's amber outline, shown only while the keyboard is in use. Text fields sync their SwiftUI `@FocusState` with the navigation focus in both directions.

**Recorder.** An armed `HotkeyRecorder` installs its own local monitor and swallows every key, or the Esc someone is about to bind would close the window. The order in which local monitors run is not defined, so the navigation monitor asks whether a recorder is armed and stays out of its way. Command-1 to Command-3 disarm the recorder and go on to the menu: as a global toggle shortcut they would take the chord from every app. Key repeats are ignored, so the Enter that armed the recorder through its "Ändern" option cannot become the binding. Arming by keyboard goes through `recorderArmRequest`, which the matching recorder picks up. Being a local monitor, the recorder only applies while Roger is frontmost.

## Alternatives

### AppKit's key view loop

Depends on a system setting the user may not have turned on, skips the SwiftUI buttons when it is off, lets text fields keep Tab, and draws the blue system focus ring.

## Consequences

- Keyboard behaviour is the same whatever the system setting says, and is covered by tests at the level of `FocusCycle` and `OptionCursor`.
- Every new control in the main window has to be registered as an area or option, or the keyboard cannot reach it. New areas go into `FocusArea.order(for:)`.
- Any other local key monitor in the main window has to coordinate with the navigation monitor, as the recorder does.
- On Einstellungen a focused panel, and then the option under the cursor, scrolls into view without an anchor, so the view scrolls only as far as needed.
