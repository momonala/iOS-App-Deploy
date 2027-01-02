import Foundation
import Network

/// Serves a few files over HTTP to this Mac only.
final class FileServer: Sendable {
    struct File: Sendable {
        let type: String
        let content: Data
    }

    let port: UInt16
    private let listener: NWListener
    private let queue = DispatchQueue(label: "ios-deploy.file-server")

    private init(listener: NWListener, port: UInt16) {
        self.listener = listener
        self.port = port
    }

    deinit { listener.cancel() }

    /// Listens on a free port, and refuses connections until there are files.
    static func start() async throws -> FileServer {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { $0.cancel() }
        let states = AsyncStream<NWListener.State> { continuation in
            listener.stateUpdateHandler = { continuation.yield($0) }
        }
        listener.start(queue: DispatchQueue(label: "ios-deploy.file-server.listener"))
        for await state in states {
            switch state {
            case .ready:
                if let port = listener.port { return FileServer(listener: listener, port: port.rawValue) }
            case .failed(let error): throw error
            default: continue
            }
        }
        throw CancellationError()
    }

    /// `onSent` gets the path of every file that was sent in full.
    func serve(_ files: [String: File], onSent: @escaping @Sendable (String) -> Void) {
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            Self.receive(on: connection, buffer: Data()) { Self.answer($0, on: connection, files: files, onSent: onSent) }
        }
    }

    private static func receive(on connection: NWConnection, buffer: Data, then answer: @escaping @Sendable (String) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { data, _, isComplete, error in
            let buffer = buffer + (data ?? Data())
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                answer(String(decoding: buffer[..<end.lowerBound], as: UTF8.self))
            } else if isComplete || error != nil || buffer.count > 64 * 1024 {
                connection.cancel()
            } else {
                receive(on: connection, buffer: buffer, then: answer)
            }
        }
    }

    private static func answer(
        _ request: String, on connection: NWConnection, files: [String: File], onSent: @escaping @Sendable (String) -> Void
    ) {
        let words = request.prefix { !$0.isNewline }.split(separator: " ")
        let method = words.first ?? ""
        let path = words.dropFirst().first.map(String.init) ?? ""
        let file = files[path]
        let status = file == nil ? "404 Not Found" : "200 OK"
        let head = """
        HTTP/1.1 \(status)\r
        Content-Type: \(file?.type ?? "text/plain")\r
        Content-Length: \(file?.content.count ?? 0)\r
        Cache-Control: no-store\r
        Connection: close\r
        \r

        """
        let sendsFile = method == "GET" && file != nil
        connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
        connection.send(content: sendsFile ? file?.content : nil, contentContext: .finalMessage, completion: .contentProcessed { error in
            if error == nil, sendsFile { onSent(path) }
        })
    }
}
