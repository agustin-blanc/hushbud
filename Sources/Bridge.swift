import Foundation

/// The app side of the link to the Chrome extension: a user-only Unix socket that
/// native-host shims connect to. Everything runs on the core queue.
final class Bridge {
    private let queue: DispatchQueue
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var clients: [Int32: Client] = [:]

    /// Called on the core queue for every message from the extension.
    var onMessage: ([String: Any]) -> Void = { _ in }
    /// Called on the core queue when the last extension connection closes.
    var onAllDisconnected: () -> Void = {}

    var hasClients: Bool { !clients.isEmpty }

    private final class Client {
        let fd: Int32
        let source: DispatchSourceRead
        var buffer = Data()
        init(fd: Int32, source: DispatchSourceRead) {
            self.fd = fd
            self.source = source
        }
    }

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    func start() throws {
        try FileManager.default.createDirectory(at: UnixSocket.directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        unlink(UnixSocket.path)
        guard var address = UnixSocket.makeAddress(UnixSocket.path) else {
            throw BridgeError("Socket path too long: \(UnixSocket.path)")
        }
        let fd = UnixSocket.makeSocket()
        guard fd >= 0 else { throw BridgeError("socket() failed: \(String(cString: strerror(errno)))") }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            close(fd)
            throw BridgeError("bind() failed: \(String(cString: strerror(errno)))")
        }
        chmod(UnixSocket.path, 0o600)
        guard listen(fd, 4) == 0 else {
            close(fd)
            throw BridgeError("listen() failed: \(String(cString: strerror(errno)))")
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        listenFD = fd

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptClients() }
        source.resume()
        acceptSource = source
        log("Waiting for the Chrome extension on \(UnixSocket.path).")
    }

    /// Sends a message to every connected extension (normally one).
    func send(_ message: [String: Any]) {
        guard let frame = Framing.encode(message) else { return }
        for client in clients.values where !UnixSocket.writeAll(client.fd, frame) {
            drop(client, reason: "write failed")
        }
    }

    private func acceptClients() {
        while true {
            let fd = accept(listenFD, nil, nil)
            if fd < 0 { return }  // EAGAIN: no more pending connections.
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK)
            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            let client = Client(fd: fd, source: source)
            source.setEventHandler { [weak self, weak client] in
                guard let self, let client else { return }
                self.read(from: client)
            }
            source.setCancelHandler { close(fd) }
            clients[fd] = client
            source.resume()
            log("Chrome extension connected.")
        }
    }

    private func read(from client: Client) {
        var chunk = [UInt8](repeating: 0, count: 65_536)
        let count = Darwin.read(client.fd, &chunk, chunk.count)
        if count <= 0 {
            if count < 0 && errno == EINTR { return }
            drop(client, reason: "closed")
            return
        }
        client.buffer.append(contentsOf: chunk[0..<count])
        guard let messages = Framing.decode(&client.buffer) else {
            drop(client, reason: "invalid frame")
            return
        }
        messages.forEach(onMessage)
    }

    private func drop(_ client: Client, reason: String) {
        guard clients.removeValue(forKey: client.fd) != nil else { return }
        client.source.cancel()
        log("Chrome extension disconnected (\(reason)).")
        if clients.isEmpty { onAllDisconnected() }
    }
}

struct BridgeError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
