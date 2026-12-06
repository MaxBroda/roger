import CoreAudio
import Foundation

public enum AudioDeviceEnumerator {
    public struct OutputRoute: Equatable, Sendable {
        public let deviceID: AudioDeviceID
        public let transport: InputDevice.Transport
    }

    /// Includes loopback drivers; ``dictationDevices()`` is the list to offer.
    public static func inputDevices() -> [InputDevice] {
        deviceIDs().compactMap(inputDevice(for:))
    }

    public static func dictationDevices() -> [InputDevice] {
        inputDevices().filter(\.canCaptureVoice)
    }

    public static func systemDefaultInputDevice() -> InputDevice? {
        guard let id = defaultInputDeviceID() else { return nil }
        return inputDevice(for: id)
    }

    /// `nil` only if CoreAudio offers no input device at all.
    public static func resolve(_ selection: InputDeviceSelection) -> ResolvedInputDevice? {
        resolve(selection, available: inputDevices(), systemDefault: systemDefaultInputDevice())
    }

    public static func resolve(
        _ selection: InputDeviceSelection,
        available: [InputDevice],
        systemDefault: InputDevice?
    ) -> ResolvedInputDevice? {
        switch selection {
        case .automatic:
            if let systemDefault, systemDefault.canCaptureVoice {
                return ResolvedInputDevice(device: systemDefault, isSubstitute: false)
            }
            if let builtIn = builtIn(in: available) {
                return ResolvedInputDevice(device: builtIn, isSubstitute: true)
            }
            if let voiceCapable = available.first(where: \.canCaptureVoice) {
                return ResolvedInputDevice(device: voiceCapable, isSubstitute: true)
            }
            return systemDefault.map { ResolvedInputDevice(device: $0, isSubstitute: false) }
        case .builtIn:
            if let builtIn = builtIn(in: available) {
                return ResolvedInputDevice(device: builtIn, isSubstitute: false)
            }
            if let systemDefault, systemDefault.canCaptureVoice {
                return ResolvedInputDevice(device: systemDefault, isSubstitute: false)
            }
            if let voiceCapable = available.first(where: \.canCaptureVoice) {
                return ResolvedInputDevice(device: voiceCapable, isSubstitute: true)
            }
            return systemDefault.map { ResolvedInputDevice(device: $0, isSubstitute: false) }
        case .explicit(let uid):
            if let pinned = available.first(where: { $0.uid == uid }), pinned.canCaptureVoice {
                return ResolvedInputDevice(device: pinned, isSubstitute: false)
            }
            if let builtIn = builtIn(in: available) {
                return ResolvedInputDevice(device: builtIn, isSubstitute: true)
            }
            if let systemDefault, systemDefault.canCaptureVoice {
                return ResolvedInputDevice(device: systemDefault, isSubstitute: true)
            }
            if let voiceCapable = available.first(where: \.canCaptureVoice) {
                return ResolvedInputDevice(device: voiceCapable, isSubstitute: true)
            }
            return systemDefault.map { ResolvedInputDevice(device: $0, isSubstitute: true) }
        }
    }

    private static func builtIn(in devices: [InputDevice]) -> InputDevice? {
        devices.first { $0.transport == .builtIn }
    }

    public static func defaultOutputRoute() -> OutputRoute? {
        guard let id = defaultOutputDeviceID() else { return nil }
        return OutputRoute(deviceID: id, transport: transport(for: id))
    }

    public static func isDefaultOutputRunning() -> Bool {
        guard let id = defaultOutputDeviceID() else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &running) == noErr else {
            return false
        }
        return running != 0
    }

    private static func deviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size
        )
        guard status == noErr, size > 0 else { return [] }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &ids
        )
        return status == noErr ? ids : []
    }

    private static func defaultInputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return (status == noErr && deviceID != 0) ? deviceID : nil
    }

    private static func defaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return (status == noErr && deviceID != 0) ? deviceID : nil
    }

    private static func inputDevice(for id: AudioDeviceID) -> InputDevice? {
        guard hasInputStreams(id) else { return nil }
        guard let uid = stringProperty(id, selector: kAudioDevicePropertyDeviceUID) else { return nil }
        let name = stringProperty(id, selector: kAudioObjectPropertyName) ?? "Unbekannt"
        let rawTransport = transport(for: id)
        // CoreAudio reports Continuity mics (iPhone, iPad, Watch) as built-in.
        let finalTransport: InputDevice.Transport
        if rawTransport == .builtIn && looksLikeContinuityMic(name) {
            finalTransport = .continuity
        } else {
            finalTransport = rawTransport
        }
        return InputDevice(
            uid: uid,
            name: name,
            transport: finalTransport,
            audioDeviceID: id
        )
    }

    private static func looksLikeContinuityMic(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return ["iphone", "ipad", "watch"].contains { lowered.contains($0) }
    }

    private static func hasInputStreams(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else {
            return false
        }
        let bufferListPointer = UnsafeMutablePointer<AudioBufferList>.allocate(capacity: Int(size))
        defer { bufferListPointer.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, bufferListPointer) == noErr else {
            return false
        }
        let list = UnsafeMutableAudioBufferListPointer(bufferListPointer)
        return list.contains { $0.mNumberChannels > 0 }
    }

    private static func transport(for id: AudioDeviceID) -> InputDevice.Transport {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else {
            return .unknown
        }
        switch value {
        case kAudioDeviceTransportTypeBuiltIn: return .builtIn
        case kAudioDeviceTransportTypeUSB,
             kAudioDeviceTransportTypeFireWire,
             kAudioDeviceTransportTypeThunderbolt,
             kAudioDeviceTransportTypePCI,
             kAudioDeviceTransportTypeDisplayPort,
             kAudioDeviceTransportTypeHDMI:
            return .wired
        case kAudioDeviceTransportTypeBluetooth,
             kAudioDeviceTransportTypeBluetoothLE:
            return .bluetooth
        case kAudioDeviceTransportTypeAggregate:
            return .aggregate
        case kAudioDeviceTransportTypeVirtual,
             kAudioDeviceTransportTypeAirPlay,
             kAudioDeviceTransportTypeAVB:
            return .virtual
        default:
            return .unknown
        }
    }

    private static func stringProperty(
        _ id: AudioDeviceID,
        selector: AudioObjectPropertySelector
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name)
        guard status == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }
}
