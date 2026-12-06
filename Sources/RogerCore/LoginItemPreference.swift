import Foundation
import ServiceManagement

/// No `UserDefaults` mirror: the `SMAppService` registration is the source of truth.
public struct LoginItemPreference: Sendable {
    public init() {}

    public var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
