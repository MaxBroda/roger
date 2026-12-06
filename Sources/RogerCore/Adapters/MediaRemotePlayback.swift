import Foundation
import os

/// `@unchecked Sendable`: the mutable state below is guarded by `lock`.
public final class MediaRemotePlayback: MediaPlaybackControlling, @unchecked Sendable {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "media"
    )

    private static let frameworkPath =
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"

    private enum Command: Int32 {
        case play = 0
        case pause = 1
    }

    private typealias SendCommand = @convention(c) (Int32, CFDictionary?) -> Bool

    /// How long a Bluetooth headset lingers in call mode after the microphone closes.
    private static let bluetoothResumeDelay: Duration = .seconds(2)
    private static let terminationPollIntervalSeconds: TimeInterval = 0.05

    private let preference: MusicPausePreference
    private let nowPlaying: any NowPlayingProbing
    /// Serial: a resume must never overtake its pause.
    private let queue = DispatchQueue(label: "com.mbr.roger.media")
    private let lock = NSLock()
    private var sendCommand: SendCommand?
    private var loadAttempted = false
    private var didPause = false
    private var routeBeforePause: AudioDeviceEnumerator.OutputRoute?
    /// Bumped per dictation; a resume from an older one leaves the music to the newer one.
    private var sessionEpoch = 0
    private var isTerminating = false

    public init(
        preference: MusicPausePreference = MusicPausePreference(),
        nowPlaying: any NowPlayingProbing = NowPlayingMonitor()
    ) {
        self.preference = preference
        self.nowPlaying = nowPlaying
    }

    public func warmUp() {
        guard preference.pausesMusic else { return }
        queue.async {
            _ = self.loadedSendCommand()
            _ = self.nowPlaying.isPlaying()
        }
    }

    public func pauseForDictation() {
        guard preference.pausesMusic else { return }
        // Bumped before the dispatch, so an earlier resume still waiting on the queue sees it.
        lock.withLock { sessionEpoch += 1 }
        queue.async { self.pause() }
    }

    public func resumeAfterDictation(waitingForRoute: Bool) {
        guard waitingForRoute else {
            // Quit: runs synchronously, since afterwards there may be no process left;
            // `isTerminating` cuts a running Bluetooth wait short.
            lock.withLock { isTerminating = true }
            queue.sync { self.resume(waitingForRoute: false) }
            return
        }
        queue.async { self.resume(waitingForRoute: true) }
    }

    private func pause() {
        guard !lock.withLock({ didPause }) else { return }
        let route = AudioDeviceEnumerator.defaultOutputRoute()
        guard AudioDeviceEnumerator.isDefaultOutputRunning() || nowPlaying.isPlaying() else {
            Self.log.info("Nothing playing — nothing to pause.")
            return
        }
        guard send(.pause) else { return }
        lock.withLock {
            didPause = true
            routeBeforePause = route
        }
    }

    private func resume(waitingForRoute: Bool) {
        let (shouldResume, baseline, epoch) = lock.withLock {
            (didPause, routeBeforePause, sessionEpoch)
        }
        guard shouldResume else { return }
        if waitingForRoute { waitForHeadsetToLeaveCallMode(baseline) }
        let committed = lock.withLock { () -> Bool in
            guard sessionEpoch == epoch else { return false }
            didPause = false
            routeBeforePause = nil
            return true
        }
        if committed { _ = send(.play) }
    }

    /// A fixed wait: the output sample rate is no reliable tell that a headset left call mode.
    private func waitForHeadsetToLeaveCallMode(_ baseline: AudioDeviceEnumerator.OutputRoute?) {
        guard baseline?.transport == .bluetooth else { return }
        let deadline = ContinuousClock.now + Self.bluetoothResumeDelay
        while ContinuousClock.now < deadline {
            guard !lock.withLock({ isTerminating }) else { return }
            Thread.sleep(forTimeInterval: Self.terminationPollIntervalSeconds)
        }
    }

    /// `true` only means macOS accepted the command, not that a player acted on it.
    private func send(_ command: Command) -> Bool {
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
