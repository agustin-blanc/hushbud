import Foundation

/// Chrome native messaging framing: a 4-byte little-endian length, then UTF-8 JSON.
/// The app uses the same framing on its Unix socket, so the native-host shim can
/// copy bytes in both directions without parsing them.
enum Framing {
    /// Chrome limits host-to-extension messages to 1 MB; we never need more.
    static let maxMessageBytes = 1_048_576

    static func encode(_ message: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(message),
              let json = try? JSONSerialization.data(withJSONObject: message),
              json.count <= maxMessageBytes else { return nil }
        var length = UInt32(json.count).littleEndian
        var frame = Data(bytes: &length, count: 4)
        frame.append(json)
        return frame
    }

    /// Removes every complete frame from `buffer` and returns the decoded messages.
    /// Incomplete data stays in the buffer. Returns nil if the stream is corrupt
    /// (oversized frame), in which case the connection should be dropped.
    static func decode(_ buffer: inout Data) -> [[String: Any]]? {
        var messages: [[String: Any]] = []
        while buffer.count >= 4 {
            let header = buffer.prefix(4)
            let length = header.withUnsafeBytes { raw -> Int in
                Int(UInt32(littleEndian: raw.loadUnaligned(as: UInt32.self)))
            }
            guard length <= maxMessageBytes else { return nil }
            guard buffer.count >= 4 + length else { break }
            let body = buffer.subdata(in: buffer.startIndex + 4 ..< buffer.startIndex + 4 + length)
            buffer.removeSubrange(buffer.startIndex ..< buffer.startIndex + 4 + length)
            if let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                messages.append(object)
            }
        }
        return messages
    }
}
