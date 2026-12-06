import SwiftUI

struct SegmentedSelector<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    /// The labels serve as keyboard option ids, so they must be unique.
    var keyboardArea: FocusArea?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                segment(option)
                    // A `Rectangle` without a height as a sibling would stretch the switch vertically.
                    .overlay(alignment: .leading) {
                        if index > 0 {
                            Rectangle()
                                .fill(Design.Palette.surfaceBorder)
                                .frame(width: Design.Border.hairline)
                        }
                    }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Design.Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                .strokeBorder(Design.Palette.surfaceBorder, lineWidth: Design.Border.hairline)
        }
    }

    private func segment(_ option: (value: Value, label: String)) -> some View {
        let isActive = option.value == selection
        return Button {
            selection = option.value
        } label: {
            Text(option.label)
                .textStyle(Design.Typography.label)
                .foregroundStyle(isActive ? Design.Palette.accentAmber : Design.Palette.textSecondary)
                .padding(.horizontal, Design.Space.lg)
                .padding(.vertical, Design.Space.sm)
                .frame(maxWidth: .infinity)
                .background(isActive ? Design.Palette.controlBackground : .clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(SegmentMark(id: option.label, area: keyboardArea))
    }
}

private struct SegmentMark: ViewModifier {
    let id: String
    let area: FocusArea?

    func body(content: Content) -> some View {
        if let area {
            content.keyboardOption(id, in: area, inside: true)
        } else {
            content
        }
    }
}
