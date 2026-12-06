import AVFoundation
import AppKit
import ApplicationServices
import IOKit.hid

public enum PermissionStatus: Sendable, Equatable, CustomStringConvertible {
    case granted
    case denied
    case notDetermined

    public var isGranted: Bool { self == .granted }

    public var description: String {
        switch self {
        case .granted: "erteilt"
        case .denied: "verweigert"
        case .notDetermined: "noch nicht gefragt"
        }
    }
}

public struct PermissionsSnapshot: Sendable, Equatable {
    public let microphone: PermissionStatus
    public let inputMonitoring: PermissionStatus
    public let accessibility: PermissionStatus

    /// Without input monitoring: a `.defaultTap` needs only accessibility, a
    /// `.listenOnly` tap would need both.
    public var isComplete: Bool {
        microphone.isGranted && accessibility.isGranted
    }
}

/// Accessibility covers intercepting keys and posting ⌘V. Input monitoring is for
/// diagnostics only. None of this is available in the App Sandbox.
public enum Permissions {
    public static func snapshot() -> PermissionsSnapshot {
        PermissionsSnapshot(
            microphone: microphoneStatus,
            inputMonitoring: inputMonitoringStatus,
            accessibility: accessibilityStatus
        )
    }

    public static var microphoneStatus: PermissionStatus {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    @discardableResult
    public static func requestMicrophone() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    public static var inputMonitoringStatus: PermissionStatus {
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: .granted
        case kIOHIDAccessTypeDenied: .denied
        default: .notDetermined
        }
    }

    public static var accessibilityStatus: PermissionStatus {
        AXIsProcessTrusted() ? .granted : .notDetermined
    }

    @discardableResult
    public static func requestAccessibility() -> Bool {
        // `kAXTrustedCheckOptionPrompt` is a global `var`, not concurrency-safe in Swift 6.
        let promptKey = "AXTrustedCheckOptionPrompt"
        return AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
    }

    public static func openSettings(for pane: SettingsPane) {
        guard let url = URL(string: pane.urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    public enum SettingsPane: Sendable {
        case accessibility
        case microphone

        var urlString: String {
            let base = "x-apple.systempreferences:com.apple.preference.security?"
            switch self {
            case .accessibility: return base + "Privacy_Accessibility"
            case .microphone: return base + "Privacy_Microphone"
            }
        }
    }
}
