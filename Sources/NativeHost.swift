import Foundation

/// Native-host mode. Chrome starts this binary (with the extension's origin as an
/// argument) when the extension calls connectNative. It only copies bytes between
/// Chrome (stdin/stdout) and the running Hushbud app (Unix socket): no parsing, no
/// audio, no permissions. It exits when either side closes.
enum NativeHost {
    static func run() -> Never {
        Log.echo = .standardError  // stdout is the native messaging channel.
        Log.prefix = "[host] "
        signal(SIGPIPE, SIG_IGN)
        // `pkill -USR1 -x Hushbud` (simulated press) also reaches this process, which
        // shares the app's name; without this it would quit and drop the connection.
        signal(SIGUSR1, SIG_IGN)

        let socketFD = UnixSocket.connectToApp()
        guard socketFD >= 0 else {
            log("Hushbud is not running (no socket at \(UnixSocket.path)). Start it with: brew services start hushbud")
            exit(1)
        }
        log("Connected Chrome to Hushbud.")

        // Chrome -> app on a background thread; app -> Chrome on this thread.
        let upstream = Thread {
            pump(from: STDIN_FILENO, to: socketFD)
            log("Chrome closed the connection.")
            exit(0)
        }
        upstream.start()
        pump(from: socketFD, to: STDOUT_FILENO)
        log("Hushbud closed the connection.")
        exit(0)
    }

    /// Copies bytes until end of file or an error on either side.
    static func pump(from source: Int32, to destination: Int32) {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(source, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { return }
            if !UnixSocket.writeAll(destination, Data(buffer[0..<count])) { return }
        }
    }
}
