# Spec Delta

## MODIFIED Requirements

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
