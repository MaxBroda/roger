import AppKit
import RogerCore
import SwiftUI

struct FileProblemNotice: View {
    let problem: StoredFileProblem
    let fileURL: URL
    let freshStart: String
    let currentRevealTarget: @MainActor @Sendable () -> URL
    let onDismiss: @MainActor @Sendable () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Design.Space.md) {
            Text(message)
                .textStyle(Design.Typography.timestamp)
                .foregroundStyle(Design.Palette.accentRed)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Design.Space.md)
            HStack(spacing: Design.Space.md) {
                Button("Im Finder zeigen", action: reveal)
                    .buttonStyle(GhostButtonStyle())
                    .keyboardOption("reveal", in: .fileNotice)
                Button("Ausblenden", action: onDismiss)
                    .buttonStyle(GhostButtonStyle(tint: Design.Palette.textSecondary))
                    .keyboardOption("dismiss", in: .fileNotice)
            }
            .keyboardArea(.fileNotice, options: [
                KeyboardOption(id: "reveal", action: reveal),
                KeyboardOption(id: "dismiss", action: onDismiss),
            ], outset: Design.Space.xs)
        }
        .padding(.horizontal, Design.Space.lg)
        .padding(.vertical, Design.Space.sm)
    }

    private var fileName: String { fileURL.lastPathComponent }

    private var message: String {
        switch problem {
        case .startedFresh(let backup):
            "\(fileName) konnte nicht gelesen werden. Roger hat sie als \(backup.lastPathComponent) gesichert und \(freshStart) neu begonnen."
        case .savedOver(let backup):
            "\(fileName) konnte nicht gelesen werden. Roger hat sie als \(backup.lastPathComponent) gesichert und den Stand aus dem Fenster gespeichert."
        case .unreadable:
            "\(fileName) enthält einen Fehler. Roger nutzt weiter den zuletzt gelesenen Stand."
        }
    }

    private func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([currentRevealTarget()])
    }
}
