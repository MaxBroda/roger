import Observation

enum MainWindowTab: Hashable {
    case log, dictionary, settings
}

/// Lives in ``MainWindowController``, not in the view: the window and its
/// SwiftUI tree are dropped on every close, and the entry points have to pick
/// the tab before the view exists.
@MainActor
@Observable
final class MainWindowNavigation {
    var tab: MainWindowTab = .log
    var query = ""
}
