import Foundation
import os

/// `@unchecked Sendable`: the mutable state below is guarded by `lock`.
public final class MediaRemotePlayback: MediaPlaybackControlling, @unchecked Sendable {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "media"
    )

    /// How long a Bluetooth headset lingers in call mode after the microphone closes.
    private static let bluetoothResumeDelay: Duration = .seconds(2)
    private static let terminationPollIntervalSeconds: TimeInterval = 0.05

    private let preference: MusicPausePreference
    private let nowPlaying: any NowPlayingProbing
    private let commands: any MediaCommandSending
    private let outputRoute: @Sendable () -> AudioDeviceEnumerator.OutputRoute?
    /// Serial: a resume must never overtake its pause.
    private let queue = DispatchQueue(label: "com.mbr.roger.media")
    private let lock = NSLock()
    private var didPause = false
    private var routeBeforePause: AudioDeviceEnumerator.OutputRoute?
    /// Bumped per dictation; a resume from an older one leaves the music to the newer one.
    private var sessionEpoch = 0
    private var isTerminating = false

    public convenience init(
        preference: MusicPausePreference = MusicPausePreference(),
        nowPlaying: any NowPlayingProbing = NowPlayingMonitor()
    ) {
        self.init(
            preference: preference,
            nowPlaying: nowPlaying,
            commands: MediaRemoteCommandSender(),
            outputRoute: AudioDeviceEnumerator.defaultOutputRoute
        )
    }

    init(
        preference: MusicPausePreference,
        nowPlaying: any NowPlayingProbing,
        commands: any MediaCommandSending,
        outputRoute: @escaping @Sendable () -> AudioDeviceEnumerator.OutputRoute?
    ) {
        self.preference = preference
        self.nowPlaying = nowPlaying
        self.commands = commands
        self.outputRoute = outputRoute
    }

    public func warmUp() {
        guard preference.pausesMusic else { return }
        queue.async {
            self.commands.load()
            _ = self.nowPlaying.isPlaying()
        }
    }

    @discardableResult
    public func pauseForDictation() -> Task<Void, Never> {
        guard preference.pausesMusic else { return Task {} }
        // Bumped before the dispatch, so an earlier resume still waiting on the queue sees it.
        lock.withLock { sessionEpoch += 1 }
        let (settled, settle) = AsyncStream<Never>.makeStream()
        queue.async {
            self.pause()
            settle.finish()
        }
        return Task { for await _ in settled {} }
    }

    public func resumeAfterDictation(waitingForRoute: Bool) {
        // Read at the call, not on the queue: a press in between must already count as newer.
        let epoch = lock.withLock { sessionEpoch }
        guard waitingForRoute else {
            // Quit: runs synchronously, since afterwards there may be no process left;
            // `isTerminating` cuts a running Bluetooth wait short.
            lock.withLock { isTerminating = true }
            queue.sync { self.resume(waitingForRoute: false, epoch: epoch) }
            return
        }
        queue.async { self.resume(waitingForRoute: true, epoch: epoch) }
    }

    private func pause() {
        guard !lock.withLock({ didPause }) else { return }
        // Asked before the pause: afterwards every player reports paused.
        guard nowPlaying.isPlaying() else {
            Self.log.info("No player is playing — nothing to pause.")
            return
        }
        let route = outputRoute()
        guard commands.send(.pause) else { return }
        lock.withLock {
            didPause = true
            routeBeforePause = route
        }
    }

    private func resume(waitingForRoute: Bool, epoch: Int) {
        let (shouldResume, baseline) = lock.withLock { (didPause, routeBeforePause) }
        guard shouldResume else { return }
        if waitingForRoute { waitForHeadsetToLeaveCallMode(baseline, epoch: epoch) }
        let committed = lock.withLock { () -> Bool in
            guard sessionEpoch == epoch else { return false }
            didPause = false
            routeBeforePause = nil
            return true
        }
        if committed { _ = commands.send(.play) }
    }

    /// A fixed wait: the output sample rate is no reliable tell that a headset left call mode.
    /// Ends early on quit or when a newer dictation starts, whose pause waits on this queue.
    private func waitForHeadsetToLeaveCallMode(_ baseline: AudioDeviceEnumerator.OutputRoute?, epoch: Int) {
        guard baseline?.transport == .bluetooth else { return }
        let deadline = ContinuousClock.now + Self.bluetoothResumeDelay
        while ContinuousClock.now < deadline {
            guard !lock.withLock({ isTerminating || sessionEpoch != epoch }) else { return }
            Thread.sleep(forTimeInterval: Self.terminationPollIntervalSeconds)
        }
    }
}

enum MediaCommand: Int32 {
    case play = 0
    case pause = 1
}

protocol MediaCommandSending: Sendable {
    func load()
    /// `true` only means macOS accepted the command, not that a player acted on it.
    func send(_ command: MediaCommand) -> Bool
}

/// `@unchecked Sendable`: the loaded symbol is guarded by `lock`.
final class MediaRemoteCommandSender: MediaCommandSending, @unchecked Sendable {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "media"
    )

    private static let frameworkPath =
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"

    private typealias SendCommand = @convention(c) (Int32, CFDictionary?) -> Bool

    private let lock = NSLock()
    private var sendCommand: SendCommand?
    private var loadAttempted = false

    func load() {
        _ = loadedSendCommand()
    }

    func send(_ command: MediaCommand) -> Bool {
        guard let sendCommand = loadedSendCommand() else { return false }
        let accepted = sendCommand(command.rawValue, nil)
        Self.log.info(
            "MediaRemote \(String(describing: command), privacy: .public) accepted=\(accepted, privacy: .public)"
        )
        return accepted
    }

    private func loadedSendCommand() -> SendCommand? {
        lock.withLock {
            if loadAttempted { return sendCommand }
            loadAttempted = true

            guard let handle = dlopen(Self.frameworkPath, RTLD_NOW) else {
                let reason = dlerror().map { String(cString: $0) } ?? "unbekannt"
                Self.log.error("MediaRemote could not be loaded: \(reason, privacy: .public)")
                return nil
            }
            guard let symbol = dlsym(handle, "MRMediaRemoteSendCommand") else {
                Self.log.error("MediaRemote has no MRMediaRemoteSendCommand — feature stays off.")
                return nil
            }
            sendCommand = unsafeBitCast(symbol, to: SendCommand.self)
            return sendCommand
        }
    }
}
