import Foundation
import Testing

@testable import RogerCore

private struct StubNowPlaying: NowPlayingProbing {
    let playing: Bool
    func isPlaying() -> Bool { playing }
}

private final class RecordingCommands: MediaCommandSending, @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [MediaCommand] = []

    var commands: [MediaCommand] { lock.withLock { sent } }

    func load() {}

    func send(_ command: MediaCommand) -> Bool {
        lock.withLock { sent.append(command) }
        return true
    }
}

struct MediaRemotePlaybackTests {
    private func makePlayback(
        playerPlaying: Bool,
        outputTransport: InputDevice.Transport? = nil
    ) -> (MediaRemotePlayback, RecordingCommands) {
        let defaults = UserDefaults(suiteName: "MediaRemotePlaybackTests-\(UUID().uuidString)")!
        let preference = MusicPausePreference(defaults: defaults)
        preference.store(true)
        let commands = RecordingCommands()
        let playback = MediaRemotePlayback(
            preference: preference,
            nowPlaying: StubNowPlaying(playing: playerPlaying),
            commands: commands,
            outputRoute: { outputTransport.map { .init(deviceID: 1, transport: $0) } }
        )
        return (playback, commands)
    }

    @Test func pausierterPlayerWirdNichtAngefasstAuchWennAndererTonLaeuft() async {
        let (playback, commands) = makePlayback(playerPlaying: false)

        await playback.pauseForDictation().value
        playback.resumeAfterDictation(waitingForRoute: false)

        #expect(commands.commands.isEmpty)
    }

    @Test func spielenderPlayerWirdPausiertUndDanachFortgesetzt() async {
        let (playback, commands) = makePlayback(playerPlaying: true)

        await playback.pauseForDictation().value
        #expect(commands.commands == [.pause])

        playback.resumeAfterDictation(waitingForRoute: false)
        #expect(commands.commands == [.pause, .play])
    }

    @Test func ausgeschalteteEinstellungSendetNichts() async {
        let defaults = UserDefaults(suiteName: "MediaRemotePlaybackTests-\(UUID().uuidString)")!
        let commands = RecordingCommands()
        let playback = MediaRemotePlayback(
            preference: MusicPausePreference(defaults: defaults),
            nowPlaying: StubNowPlaying(playing: true),
            commands: commands,
            outputRoute: { nil }
        )

        await playback.pauseForDictation().value
        playback.resumeAfterDictation(waitingForRoute: false)

        #expect(commands.commands.isEmpty)
    }

    @Test func neuesDiktatWartetNichtAufDieBluetoothPauseDesVorigen() async {
        let (playback, commands) = makePlayback(playerPlaying: true, outputTransport: .bluetooth)
        await playback.pauseForDictation().value
        playback.resumeAfterDictation(waitingForRoute: true)

        let start = ContinuousClock.now
        await playback.pauseForDictation().value

        #expect(ContinuousClock.now - start < .milliseconds(500))
        #expect(commands.commands == [.pause])
    }
}
