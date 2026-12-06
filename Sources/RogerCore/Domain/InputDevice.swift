import Foundation

public struct InputDevice: Equatable, Sendable, Identifiable {
    public enum Transport: Sendable, Equatable {
        case builtIn
        case wired          // USB, Thunderbolt, 3.5 mm jack
        case bluetooth      // AirPods, headsets; recording switches them to HFP
        case continuity     // iPhone / iPad / Apple Watch mic via Continuity
        case aggregate      // Aggregate / Multi-Output — no single transport
        case virtual        // Loopback, Screen Sharing, BlackHole …
        case unknown
    }

    /// CoreAudio's device UID, stable across reboots and reconnects. Persist this.
    public let uid: String
    public let name: String
    public let transport: Transport
    /// Valid only within this process; do not persist.
    public let audioDeviceID: UInt32

    public var id: String { uid }

    public init(uid: String, name: String, transport: Transport, audioDeviceID: UInt32) {
        self.uid = uid
        self.name = name
        self.transport = transport
        self.audioDeviceID = audioDeviceID
    }

    /// Loopback drivers and AirPlay receivers carry what others play: recording
    /// from one succeeds and yields digital silence. Aggregates wrap a real capsule.
    public var canCaptureVoice: Bool {
        transport != .virtual
    }

    public var isRecommendedForDictation: Bool {
        switch transport {
        case .builtIn, .wired: return true
        case .bluetooth, .continuity, .aggregate, .virtual, .unknown: return false
        }
    }
}
