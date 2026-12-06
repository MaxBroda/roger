import Foundation
import os

/// Returns the script's stdout, or `nil` if it could not launch, failed or timed out.
protocol NowPlayingScriptRunning: Sendable {
    func run(scriptURL: URL, timeout: TimeInterval) -> String?
}

struct OSAScriptRunner: NowPlayingScriptRunning {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "media"
    )

    func run(scriptURL: URL, timeout: TimeInterval) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", scriptURL.path]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            Self.log.error("osascript could not launch: \(error.localizedDescription, privacy: .public)")
            return nil
        }

        let group = DispatchGroup()
        group.enter()
        process.terminationHandler = { _ in group.leave() }
        if group.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            Self.log.error("osascript timed out after \(timeout, privacy: .public)s — treating as nothing playing.")
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }

        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }
}

/// Any failure reads as "nothing playing": a wrong "playing" would later resume
/// music nobody had started.
public struct NowPlayingMonitor: NowPlayingProbing {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "media"
    )

    private let scriptURL: URL?
    private let timeout: TimeInterval
    private let runner: any NowPlayingScriptRunning

    init(bundle: Bundle = .main, timeout: TimeInterval = 0.3, runner: any NowPlayingScriptRunning) {
        self.scriptURL = bundle.url(forResource: "now-playing", withExtension: "js")
        self.timeout = timeout
        self.runner = runner
    }

    public init(bundle: Bundle = .main, timeout: TimeInterval = 0.3) {
        self.init(bundle: bundle, timeout: timeout, runner: OSAScriptRunner())
    }

    public func isPlaying() -> Bool {
        guard let scriptURL else {
            Self.log.error("now-playing.js is missing from the bundle — treating as nothing playing.")
            return false
        }
        guard let output = runner.run(scriptURL: scriptURL, timeout: timeout) else { return false }
        return Self.parse(output)
    }

    static func parse(_ output: String) -> Bool {
        guard
            let line = output.split(separator: "\n").last,
            let data = line.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let playing = json["playing"] as? Bool
        else { return false }
        return playing
    }
}
