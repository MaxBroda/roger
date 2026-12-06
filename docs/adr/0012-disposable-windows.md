# 0012. Build windows when needed and drop them when they close

Status: Accepted

## Context

Roger runs for the whole session as a menu bar app. Its windows are open for a small part of that time: the main window (Verlauf, Wörterbuch, Einstellungen as tabs, no separate settings window), the onboarding window, and the HUD bubble during a dictation.

Two platform facts make the obvious approach, one window per kind kept for the whole process, expensive or wrong:

- An `NSHostingView` keeps observing `RogerApp` and keeps running any animation in flight for as long as it exists, visible or not. A hidden window costs a frame's work for the rest of the session.
- macOS reads a window's Space binding (`collectionBehavior`) once, when the window is created. A long-lived HUD panel can end up bound to the Space it was born on, joining full-screen Spaces only through `.fullScreenAuxiliary`. Ordering it out, assigning the behaviour again and ordering it back in does not restore the binding. A freshly created panel with the same flags joins all Spaces every time.

Closing a window is also not enough to free it. `orderOut` and `close()` leave the window, and with it the whole SwiftUI render tree, in the run loop's outer autorelease pool until the next AppKit event drains it. Once a dictation stops, that event may not come for a long time.

## Decision

Windows are disposable. Each controller holds its window in an optional property, builds it on demand and drops it on close.

Main window (`MainWindowController`):

- `present(_:)` builds the `NSWindow` and its `NSHostingView` if none exists, otherwise fronts the existing one.
- `windowWillClose` stops the keyboard monitor, clears the delegate and the `window` property, then drops the content view in a deferred `Task` inside `autoreleasepool`. The deferral is needed because AppKit is still walking the window's view tree while the notification runs. The `autoreleasepool` frees the SwiftUI tree right there instead of at the next AppKit event.
- Navigation state lives in `MainWindowNavigation`, owned by the controller, not in the view. Entry points (menu bar, ⌘,, Dock) pick the tab before the view exists, and the state has to outlive the view tree that is dropped on every close.
- On close the controller resets what belongs to one opening: the search query and keyboard focus. The tab stays, and each entry point sets it anyway.
- `setFrameAutosaveName` keeps the window's position and size across rebuilds.

HUD (`HUDPanel`):

- Every bubble gets a new `NSPanel`. `show()` dismisses any old panel first. If a panel reports itself visible but is not on the active Space, it is rebuilt and the event is logged.
- `dismiss()` sets `contentView` to `nil`, closes the panel and drops the reference, all inside `autoreleasepool`. Dropping the content view tears down the SwiftUI tree at once; the pool makes the window itself go the same way.
- After a collapse the panel stays in the window system for `Design.Bubble.collapseDuration`, then goes, but only if no new dictation started meanwhile.
- One second after showing, a check logs an error if the panel is invisible or off the active Space while a dictation runs. Roger keeps recording either way, so this is the one HUD failure the user cannot see. The check waits because the Space assignment settles a moment after ordering in.
- The panel is fixed at 520 × 120 pt and transparent. Measuring `fittingSize` on a state change happens before SwiftUI has laid out the new state and clips the capsule. Its origin comes from the current main screen's `visibleFrame` on every build, so the bubble sits above the Dock and never on a display that is gone.

The HUD never takes focus, because Roger pastes into the frontmost app with ⌘V:

- Style `.borderless` and `.nonactivatingPanel`, shown with `orderFrontRegardless()`, level `.statusBar`, `hidesOnDeactivate = false`.
- `collectionBehavior` is `.canJoinAllSpaces`, `.stationary`, `.fullScreenAuxiliary`, `.ignoresCycle`: on every Space and next to full-screen apps, not moved by Space switches, not in the window cycle.
- `ignoresMouseEvents` is on unless the bubble shows its × button, so it never blocks what lies beneath. The hosting view accepts the first mouse, because a panel that never becomes key would otherwise spend the first click on activation. `acceptsMouseMovedEvents` is on so the × gets hover.

All windows set `isReleasedWhenClosed = false`. ARC owns them through the controller's property; the AppKit release on close would over-release them.

Activation policy follows the windows. In menu-bar-only mode Roger becomes a regular app before a window is ordered front, otherwise the window gets no keyboard focus. After a close the policy is recomputed in a deferred task, because `windowWillClose` runs while the window still counts as visible.

## Alternatives

### Keep each window alive and hide it

One window per kind, ordered out on close and fronted again later. Lost because a hidden hosting view keeps observing and animating for the rest of the session, and because a reused HUD panel cannot be repaired once macOS has bound it to the wrong Space.

### Repair the HUD panel in place

Order the panel out, assign `collectionBehavior` again, order it back in. Does not work: the panel was still off the active Space one second after exactly that sequence, dictation after dictation.

### Close without `autoreleasepool`

Rely on `close()` or `orderOut` and let AppKit drain the pool. The window and its SwiftUI tree stay alive until the next AppKit event, which may never come once dictation stops.

### Navigation state in the view

Keep tab and query as `@State` in `MainWindowView`. The state would vanish with every close, and an entry point could not choose the tab before the view exists.

## Consequences

- Opening a window pays for building it and its SwiftUI tree. For windows that open rarely, and a bubble that lives for one dictation, that is cheaper than keeping them.
- State that has to survive a close lives in the controller or in `RogerApp`, never in a view. View-local state starts fresh on every opening.
- Teardown of the main window must stay deferred. Dropping the content view synchronously inside `windowWillClose` pulls the view tree out from under AppKit.
- HUD code must not assume the panel exists. `collapse()` resets the expanded flag before checking for a panel, or the next bubble comes up without its motion.
- The onboarding window does not follow the pattern yet. `OnboardingWindow` keeps its window after close and only stops the model's polling. A new window should follow the main window or the HUD, not the onboarding window.
