import Foundation

/// Logging to ~/Library/Logs/Hushbud.log (rotated at 1 MB, one previous file kept)
/// and echoed to stdout, or to stderr in native-host mode, where stdout belongs to
/// Chrome's native messaging channel.
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Hushbud.log")
    static let rotatedURL = url.appendingPathExtension("1")
    static let maxBytes: UInt64 = 1_000_000

    /// Set to stderr in native-host mode.
    static var echo: FileHandle = .standardOutput
    /// Prepended to every line (e.g. "[host] ").
    static var prefix = ""

    private static let lock = NSLock()
    private static let formatter = ISO8601DateFormatter()
    private static var linesSinceRotationCheck = 0

    static func write(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        let line = "\(formatter.string(from: Date())) \(prefix)\(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        try? echo.write(contentsOf: data)  // Never throw an ObjC exception on a closed pipe.
        linesSinceRotationCheck += 1
        if linesSinceRotationCheck >= 200 {
            linesSinceRotationCheck = 0
            rotateIfNeeded()
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    /// Keeps one previous log (Hushbud.log.1) so the log never grows without limit.
    static func rotateIfNeeded() {
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? UInt64,
              size > maxBytes else { return }
        try? fm.removeItem(at: rotatedURL)
        try? fm.moveItem(at: url, to: rotatedURL)
    }
}

func log(_ message: String) {
    Log.write(message)
}
