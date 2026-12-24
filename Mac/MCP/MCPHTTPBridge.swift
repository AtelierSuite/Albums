import Foundation
import MCP
import Network
import os

final class MCPHTTPBridge: Sendable {

    typealias RequestHandler = @Sendable (MCP.HTTPRequest) async -> MCP.HTTPResponse
    typealias StateHandler = @Sendable (NWListener.State) -> Void

    private struct Client {
        let connection: NWConnection
        var task: Task<Void, Never>?
    }

    private struct State {
        var listener: NWListener?
        var isStopped = false
        var isClosed = false
        var closeWaiters: [CheckedContinuation<Void, Never>] = []
        var clients: [ObjectIdentifier: Client] = [:]
    }

    private static let maxConnections = 32
    private static let sendPieceBytes = 256 * 1024
    private static let maxDrainBytes = 8 * 1024 * 1024
    private static let drainTimeout = Duration.seconds(2)

    private let port: UInt16
    private let timeout: Duration
    private let handler: RequestHandler
    private let queue = DispatchQueue(label: "com.tsubuzaki.IllustMate.mcp.http", qos: .userInitiated)
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(port: UInt16, timeout: Duration = .seconds(30), handler: @escaping RequestHandler) {
        self.port = port
        self.timeout = timeout
        self.handler = handler
    }

    func start(onStateChange: @escaping StateHandler) throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw MCPError.internalError("Invalid port \(port)")
        }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        // Passing `on:` alongside `requiredLocalEndpoint` fails with EINVAL on macOS,
        // so bind loopback + port exclusively through `requiredLocalEndpoint`.
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)

        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else {
                connection.cancel()
                return
            }
            self.accept(connection)
        }
        listener.stateUpdateHandler = { [weak self] newState in
            if case .cancelled = newState {
                self?.didClose()
            }
            onStateChange(newState)
        }
        state.withLock { $0.listener = listener }
        listener.start(queue: queue)
    }

    func stop() {
        let listener = state.withLock { state in
            state.isStopped = true
            if state.listener == nil {
                state.isClosed = true
            }
            return state.listener
        }
        listener?.cancel()
        disconnectClients()
    }

    func waitUntilClosed() async {
        await withCheckedContinuation { continuation in
            let isClosed = state.withLock { state in
                if !state.isClosed {
                    state.closeWaiters.append(continuation)
                }
                return state.isClosed
            }
            if isClosed {
                continuation.resume()
            }
        }
    }

    func disconnectClients() {
        let clients = state.withLock { state in
            defer { state.clients = [:] }
            return Array(state.clients.values)
        }
        for client in clients {
            client.task?.cancel()
            client.connection.cancel()
        }
    }

    private func didClose() {
        let waiters = state.withLock { state in
            defer { state.closeWaiters = [] }
            state.isClosed = true
            return state.closeWaiters
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        let isAccepted = state.withLock { state in
            guard !state.isStopped, state.clients.count < Self.maxConnections else { return false }
            state.clients[id] = Client(connection: connection)
            return true
        }
        guard isAccepted else {
            connection.cancel()
            return
        }
        connection.stateUpdateHandler = { [weak self] newState in
            switch newState {
            case .failed:
                connection.cancel()
            case .cancelled:
                self?.state.withLock { $0.clients.removeValue(forKey: id) }?.task?.cancel()
                connection.stateUpdateHandler = nil
            default:
                break
            }
        }
        connection.start(queue: queue)
        let task = Task {
            try? await self.serve(connection)
            connection.cancel()
        }
        let isActive = state.withLock { state in
            state.clients[id]?.task = task
            return state.clients[id] != nil
        }
        if !isActive {
            task.cancel()
        }
    }

    private func serve(_ connection: NWConnection) async throws {
        let request: MCPHTTPRequest
        do {
            guard let received = try await limited(connection, to: timeout, {
                try await Self.receiveRequest(from: connection)
            }) else { return }
            request = received
        } catch let refusal as MCPHTTPReader.Refusal {
            try await refuse(refusal, on: connection)
            return
        }
        Self.cancelOnDisconnect(connection)
        let response = await handler(MCP.HTTPRequest(
            method: request.method,
            headerFields: request.headers,
            body: request.body.isEmpty ? nil : request.body,
            path: request.path
        ))
        try Task.checkCancellation()
        try await send(response, on: connection)
    }

    private func refuse(_ refusal: MCPHTTPReader.Refusal, on connection: NWConnection) async throws {
        let error = Self.reasonPhrase(for: refusal.status)
        try await send(.data(
            Data("{\"error\":\"\(error)\"}".utf8),
            statusCode: refusal.status,
            headers: ["Content-Type": "application/json"]
        ), on: connection)
        // Closing with unread input resets the connection, and the client loses the answer.
        try await limited(connection, to: Self.drainTimeout) {
            var drained = 0
            while drained < Self.maxDrainBytes, let data = try await Self.receive(from: connection) {
                drained += data.count
            }
        }
    }

    private func send(_ response: MCP.HTTPResponse, on connection: NWConnection) async throws {
        var headers = response.headers
        guard case .stream(let stream) = response.body else {
            let body = response.bodyData ?? Data()
            headers["Content-Length"] = String(body.count)
            let payload = Self.responseHead(statusCode: response.statusCode, headers: headers) + body
            try await sendInPieces(payload, on: connection)
            return
        }
        let head = Self.responseHead(statusCode: response.statusCode, headers: headers)
        try await sendInPieces(head, on: connection)
        for try await chunk in stream {
            try await sendInPieces(chunk, on: connection)
        }
    }

    private func sendInPieces(_ data: Data, on connection: NWConnection) async throws {
        var start = data.startIndex
        while start < data.endIndex {
            let end = data.index(start, offsetBy: Self.sendPieceBytes, limitedBy: data.endIndex) ?? data.endIndex
            let piece = data[start..<end]
            try await limited(connection, to: timeout) { try await Self.send(piece, on: connection) }
            start = end
        }
    }

    private func limited<T: Sendable>(
        _ connection: NWConnection,
        to duration: Duration,
        _ body: () async throws -> T
    ) async throws -> T {
        let deadline = Task {
            guard (try? await Task.sleep(for: duration)) != nil else { return }
            connection.cancel()
        }
        defer { deadline.cancel() }
        return try await body()
    }

    private static func receiveRequest(from connection: NWConnection) async throws -> MCPHTTPRequest? {
        var reader = MCPHTTPReader()
        while let data = try await receive(from: connection) {
            if let request = try reader.append(data) { return request }
        }
        return nil
    }

    private static func cancelOnDisconnect(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, isComplete, error in
            if isComplete || error != nil {
                connection.cancel()
            } else {
                cancelOnDisconnect(connection)
            }
        }
    }

    private static func receive(from connection: NWConnection) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { data, _, _, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func send(_ data: Data, on connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    private static func responseHead(statusCode: Int, headers: [String: String]) -> Data {
        var headerText = "HTTP/1.1 \(statusCode) \(reasonPhrase(for: statusCode))\r\n"
        for (key, value) in headers where key.lowercased() != "connection" {
            headerText += "\(key): \(value)\r\n"
        }
        headerText += "Connection: close\r\n\r\n"
        return Data(headerText.utf8)
    }

    private static func reasonPhrase(for statusCode: Int) -> String {
        switch statusCode {
        case 200: "OK"
        case 202: "Accepted"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 406: "Not Acceptable"
        case 413: "Payload Too Large"
        case 415: "Unsupported Media Type"
        case 421: "Misdirected Request"
        case 431: "Request Header Fields Too Large"
        case 501: "Not Implemented"
        default: "Internal Server Error"
        }
    }
}
