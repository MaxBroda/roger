import SwiftUI

extension View {
    /// Option actions must read state when they run: they are re-registered only
    /// when ids or enabled flags change.
    func keyboardArea(
        _ area: FocusArea,
        options: [KeyboardOption],
        cornerRadius: CGFloat = Design.Radius.md,
        outset: CGFloat = 0
    ) -> some View {
        modifier(KeyboardAreaModifier(area: area, options: options, cornerRadius: cornerRadius, outset: outset))
    }

    /// Arrow keys scroll, nothing gets selected; an inactive area is skipped in the Tab order.
    func keyboardScrollArea(_ area: FocusArea, isActive: Bool = true) -> some View {
        modifier(KeyboardScrollModifier(area: area, isActive: isActive))
    }

    /// The id doubles as scroll target. `inside` draws the mark within the option,
    /// for controls that clip their edges.
    func keyboardOption(
        _ id: String,
        in area: FocusArea,
        cornerRadius: CGFloat = Design.Radius.sm,
        inside: Bool = false
    ) -> some View {
        modifier(KeyboardOptionMark(id: id, area: area, cornerRadius: cornerRadius, inside: inside))
            .id(id)
    }
}

private struct KeyboardAreaModifier: ViewModifier {
    let area: FocusArea
    let options: [KeyboardOption]
    let cornerRadius: CGFloat
    /// For a group of loose controls: the frame goes around them, not on them.
    let outset: CGFloat

    @Environment(MainWindowNavigation.self) private var navigation: MainWindowNavigation?

    private var signature: [String] {
        options.map { "\($0.id)|\($0.isEnabled)" }
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if navigation?.isHighlighted(area) == true {
                    FocusOutline(cornerRadius: cornerRadius, lineWidth: Design.Focus.areaLine)
                        .padding(-outset)
                }
            }
            .onAppear { navigation?.register(area, .options(options)) }
            .onChange(of: signature) { navigation?.register(area, .options(options)) }
            .onDisappear { navigation?.unregister(area) }
    }
}

private struct KeyboardScrollModifier: ViewModifier {
    let area: FocusArea
    let isActive: Bool

    private static let scrollStepPoints: CGFloat = 48

    @Environment(MainWindowNavigation.self) private var navigation: MainWindowNavigation?
    @State private var position = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @State private var maxOffset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: [CGFloat].self) { geometry in
                [geometry.contentOffset.y, max(0, geometry.contentSize.height - geometry.containerSize.height)]
            } action: { _, values in
                offset = values[0]
                maxOffset = values[1]
            }
            .overlay {
                if navigation?.isHighlighted(area) == true {
                    FocusOutline(cornerRadius: Design.Radius.md, lineWidth: Design.Focus.areaLine)
                        .allowsHitTesting(false)
                }
            }
            .onAppear(perform: register)
            .onChange(of: isActive, register)
            .onDisappear { navigation?.unregister(area) }
    }

    private func register() {
        guard isActive else {
            navigation?.unregister(area)
            return
        }
        navigation?.register(area, .scroll { lines in
            let target = min(max(0, offset + CGFloat(lines) * Self.scrollStepPoints), maxOffset)
            position.scrollTo(y: target)
        })
    }
}

private struct KeyboardOptionMark: ViewModifier {
    let id: String
    let area: FocusArea
    let cornerRadius: CGFloat
    let inside: Bool

    @Environment(MainWindowNavigation.self) private var navigation: MainWindowNavigation?

    func body(content: Content) -> some View {
        content.overlay {
            if navigation?.isCursor(on: id, in: area) == true {
                if inside {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Design.Palette.accentAmber.opacity(Design.Focus.cursorTint))
                        .overlay {
                            FocusOutline(cornerRadius: cornerRadius, lineWidth: Design.Focus.areaLine)
                        }
                        .padding(Design.Focus.cursorInset)
                        .allowsHitTesting(false)
                } else {
                    FocusOutline(cornerRadius: cornerRadius, lineWidth: Design.Focus.cursorLine)
                        .padding(-3)
                }
            }
        }
    }
}

private struct FocusOutline: View {
    let cornerRadius: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(Design.Palette.accentAmber, lineWidth: lineWidth)
            .allowsHitTesting(false)
    }
}
