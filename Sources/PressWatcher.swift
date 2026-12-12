import Foundation

/// Detects AirPods stem presses by following the system log.
///
/// On recent macOS versions the system rejects the AirPods mute gesture for
/// third-party apps ("no recording audio apps found that are opted in to input
/// muting"), but bluetoothd still logs "Received Software Mute (control cmd 0x27)"
/// once per press. `log stream` needs an administrator account. It only runs
/// during calls. If Apple changes that log line, presses stop being detected and
/// the log says so.
final class PressWatcher {
    static let marker = "Received Software Mute"
    static let arguments = [
        "stream", "--style", "ndjson",
        "--predicate", "process == \"bluetoothd\" AND eventMessage CONTAINS \"\(marker)\"",
    ]

    private let queue: DispatchQueue
    private var process: Process?
    private var buffer = Data()
    private var lastStart = Date.distantPast

    /// Called on the core queue for each press.
    var onPress: () -> Void = {}

    var isRunning: Bool { process != nil }
    /// Limits restarts when `log` keeps exiting (e.g. not an administrator).
    var canRestart: Bool { Date().timeIntervalSince(lastStart) > 30 }

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    /// Kills `log stream` readers left behind by a Hushbud that crashed or was
    /// force-quit during a call.
    static func killStaleReaders() {
        let pkill = Process()
        pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pkill.arguments = ["-f", "log stream .*\(marker)"]
        try? pkill.run()
        pkill.waitUntilExit()
    }

    func start() {
        guard process == nil else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        task.arguments = Self.arguments
        let output = Pipe()
        let errors = Pipe()
        task.standardOutput = output
        task.standardError = errors

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            self?.queue.async {
                guard let self, self.process === task else { return }  // Ignore a previous reader.
                self.consume(data)
            }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            if text.contains("Must be admin") {
                log("Cannot read the system log: this macOS account is not an administrator. AirPods presses can't be detected.")
            } else {
                log("System log reader: \(text)")
            }
        }
        task.terminationHandler = { [weak self] finished in
            self?.queue.async {
                guard let self, self.process === finished else { return }
                self.process = nil
                log("Stopped listening for AirPods presses (log exited with status \(finished.terminationStatus)).")
            }
        }

        lastStart = Date()
        buffer.removeAll()
        do {
            try task.run()
            process = task
            log("Listening for AirPods presses.")
        } catch {
            log("Could not start the system log reader: \(error)")
        }
    }

    func stop() {
        guard let task = process else { return }
        process = nil
        task.terminationHandler = nil
        if task.isRunning { task.terminate() }
        log("Stopped listening for AirPods presses.")
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...newline)
            if Self.isPress(line) { onPress() }
        }
    }

    /// One JSON event per line. The plain-text header ("Filtering the log data
    /// using ...") repeats the predicate, marker included, so it must not count.
    static func isPress(_ line: String) -> Bool {
        line.hasPrefix("{") && line.contains(marker)
    }
}
