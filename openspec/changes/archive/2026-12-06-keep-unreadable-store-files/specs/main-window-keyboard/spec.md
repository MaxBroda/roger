# Spec Delta

## MODIFIED Requirements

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
