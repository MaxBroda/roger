import RogerCore
import SwiftUI

/// The front panel: band switch between log, dictionary and settings on top,
/// control head below it on the two content tabs.
struct MainWindowView: View {
    let app: RogerApp
    @Bindable var navigation: MainWindowNavigation

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            VStack(spacing: Design.Space.xl) {
                tabRow
                if navigation.tab != .settings {
                    ControlHeadView(app: app)
                }
                content
            }
            .padding(Design.Space.xl)
        }
        .background(Design.Palette.background)
        .frame(minWidth: 780, minHeight: 540)
    }

    /// The left inset leaves room for the three system buttons — they sit on the
    /// transparent title bar.
    private var titleBar: some View {
        HStack(spacing: Design.Space.md) {
            Text("Roger · Felddiktiergerät")
                .textStyle(Design.Typography.windowTitle)
                .foregroundStyle(Design.Palette.textPrimary)
            Spacer()
            IndicatorLight(mode: app.isRecording ? .transmitting : (app.isRunning ? .active : .off))
        }
        .padding(.leading, 82)
        .padding(.trailing, Design.Space.xl)
        .frame(height: 38)
        .background(Design.Palette.titlebar)
        .overlay(alignment: .bottom) { FieldDivider() }
    }

    /// The search field is faded out on the settings tab instead of removed, so
    /// the row keeps its height and the content below does not shift.
    private var tabRow: some View {
        let isSearchable = navigation.tab != .settings
        return HStack(spacing: Design.Space.lg) {
            SegmentedSelector(
                options: [(.log, "Verlauf"), (.dictionary, "Wörterbuch"), (.settings, "Einstellungen")],
                selection: $navigation.tab
            )
            .frame(width: 390)

            Spacer(minLength: 0)

            FieldTextField(
                placeholder: navigation.tab == .dictionary ? "Wörterbuch durchsuchen" : "Verlauf durchsuchen",
                text: $navigation.query,
                symbol: "magnifyingglass",
                area: isSearchable ? .search : nil
            )
            .frame(width: 260)
            .opacity(isSearchable ? 1 : 0)
            .disabled(!isSearchable)
            .accessibilityHidden(!isSearchable)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch navigation.tab {
        case .log:
            TranscriptLogView(app: app, query: navigation.query)
        case .dictionary:
            DictionaryPanelView(store: app.dictionary, query: navigation.query)
        case .settings:
            SettingsView(app: app)
        }
    }
}
