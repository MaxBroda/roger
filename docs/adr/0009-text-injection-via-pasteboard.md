# 0009. Insert text through the pasteboard and a synthetic Cmd-V

Status: Accepted

## Context

A finished dictation must land at the cursor of whatever app has focus: native Cocoa apps, terminals, Electron apps, text fields in web pages, and launchers such as Raycast, Spotlight and Alfred. Roger has no knowledge of the target and no cooperation from it.

macOS offers three ways to put text into another app: write it through the accessibility API, type it as a series of synthetic key events, or place it on the pasteboard and send the paste shortcut. They differ in how many apps honour them.

The pasteboard belongs to the user. Whatever they copied before dictating must still be there afterwards.

## Decision

`PasteboardInjector` (the `TextInjecting` adapter) inserts text in four steps:

1. Snapshot the general pasteboard: for every item, the raw `Data` of every type. `NSPasteboardItem` objects are invalidated by `clearContents()`, so the snapshot keeps the bytes, not the items.
2. Clear the pasteboard and write the transcript as a string.
3. Wait briefly (30 ms) so the target sees the new contents, then post Cmd-V as a key-down and key-up pair with the command flag.
4. Wait for the paste to go through (150 ms), then clear the pasteboard and write the snapshot back.

The events are posted at the HID tap (`.cghidEventTap`), not the session tap. Raycast, Spotlight and Alfred never see session-side events, and the text would land in the app behind them.

When Roger itself is frontmost there is no target; Cmd-V would land in Roger's own search field. In that case the text is put on the pasteboard and left there, and no paste is sent. Re-inserting an entry from the history works around this: the app service reactivates the last external app first, waits briefly, then runs the same injector.

The injector checks `AXIsProcessTrusted()` first and throws a typed error if accessibility is missing. Accessibility is the one permission injection needs: it covers posting synthetic events. Input monitoring is not required for this. None of these APIs are available in the App Sandbox, so Roger is not sandboxed.

## Alternatives

### Accessibility `setValue` on the focused element

Write the text into `kAXSelectedTextAttribute` of the focused element. Works in Cocoa text views, but terminals, Electron apps and web text fields do not reliably expose an editable focused element. It would need a second route for those apps anyway, and the pasteboard route already covers the Cocoa case.

### Typing the text as synthetic key events

Post one key event per character. Terminals, Electron apps and web text fields handle synthetic single keys unreliably. A single Cmd-V is one event that every app handles the same way.

### Leave the text on the pasteboard without restoring

Simpler and avoids the restore timing, but every dictation would destroy what the user had copied.

## Consequences

- Insertion works in every app that supports paste, which is every app Roger targets.
- The two delays are a guess at how fast the target reads the pasteboard. A very slow app could read after the restore and paste the old contents. The delays are constructor parameters so they can be tuned.
- Clipboard managers see every dictation as a copy.
- Rich pasteboard contents (images, files, multiple items) survive, because the snapshot keeps all types of all items as raw data.
- Accessibility permission is required. After an ad-hoc signed rebuild macOS shows the old grant but no longer honours it, so a missing permission surfaces as a typed error, not a silent no-op.
- Any feature that inserts text (live dictation, re-insert from the history) goes through the same injector, so the frontmost-app rule and the restore apply everywhere.
