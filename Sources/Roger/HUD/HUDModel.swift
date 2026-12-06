import Observation
import RogerCore

@MainActor
@Observable
final class HUDModel {
    /// `nonisolated`: the view reads it off the main actor; it is a dimension, not state.
    nonisolated static let barCount = Design.Spectrum.bandCount

    private(set) var state: DictationState = .idle
    private(set) var bands: [Float] = Array(repeating: 0, count: HUDModel.barCount)
    private(set) var isExpanded = false
    private(set) var isCancellable = false

    func update(_ newState: DictationState, isCancellable: Bool) {
        state = newState
        self.isCancellable = isCancellable && newState == .recording
        if newState != .recording {
            bands = Array(repeating: 0, count: Self.barCount)
        }
    }

    func update(bands newBands: [Float]) {
        guard newBands.count == bands.count else { return }
        bands = newBands
    }

    func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
    }

    var isVisible: Bool {
        switch state {
        case .recording, .transcribing, .injecting: true
        case .idle, .failed: false
        }
    }
}
