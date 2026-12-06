import SwiftUI

struct IndicatorLight: View {
    enum Mode {
        case transmitting
        case active
        case off
    }

    let mode: Mode

    /// A `repeatForever` animation cannot be stopped by resetting its state; only
    /// destroying the view ends it, hence the separate branch.
    var body: some View {
        if mode == .transmitting {
            lamp.modifier(Blink())
        } else {
            lamp
        }
    }

    private var lamp: some View {
        Circle()
            .fill(color)
            .frame(width: Design.Indicator.size, height: Design.Indicator.size)
            .shadow(color: color.opacity(glows ? 0.9 : 0), radius: Design.Indicator.glowRadius)
    }

    private var color: Color {
        switch mode {
        case .transmitting: Design.Palette.accentRed
        case .active: Design.Palette.accentAmber
        case .off: Design.Palette.surfaceBorder
        }
    }

    private var glows: Bool { mode != .off }
}

private struct Blink: ViewModifier {
    @State private var isDimmed = false

    func body(content: Content) -> some View {
        content
            .opacity(isDimmed ? 0.3 : 1)
            .onAppear {
                withAnimation(
                    .easeInOut(duration: Design.Motion.blinkPeriod / 2).repeatForever()
                ) { isDimmed = true }
            }
    }
}
