import Foundation
import MCP
import Network

final class MCPHTTPBridge: @unchecked Sendable {

    typealias RequestHandler = @Sendable (MCP.HTTPRequest) async -> MCP.HTTPResponse
    typealias StateHandler = @Sendable (NWListener.State) -> Void

    private static let maxHeaderBytes = 65_536
    private static let maxBodyBytes = 64 * 1024 * 1024

    private let port: UInt16
    private let handler: RequestHandler
    private let queue = DispatchQueue(label: "com.tsubuzaki.IllustMate.mcp.http", qos: .userInitiated)
    private let lock = NSLock()
    private var listener: NWListener?
    private var activeConnections: [ObjectIdentifier: NWConnection] = [:]
    private var activeTasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    init(port: UInt16, handler: @escaping RequestHandler) {
        self.port = port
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

        let newListener = try NWListener(using: parameters)
        newListener.newConnectionHandler = { [weak self] connection in
            self?.handleNewConnection(connection)
        }
        newListener.stateUpdateHandler = onStateChange

        lock.lock()
        listener = newListener
        lock.unlock()

        newListener.start(queue: queue)
    }

    func stop() {
        lock.lock()
        let currentListener = listener
        listener = nil
        let connections = Array(activeConnections.values)
        let tasks = Array(activeTasks.values)
        activeConnections.removeAll()
        activeTasks.removeAll()
        lock.unlock()

        currentListener?.cancel()
        for connection in connections {
            connection.cancel()
        }
        for task in tasks {
            task.cancel()
        }
    }

    private func handleNewConnection(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        lock.lock()
        activeConnections[id] = connection
        lock.unlock()

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed:
                connection.cancel()
            case .cancelled:
                self?.removeConnection(id)
            default:
                break
            }
        }
        connection.start(queue: queue)
        receiveHeaders(on: connection, buffer: Data())
    }

    private func removeConnection(_ id: ObjectIdentifier) {
        lock.lock()
        activeConnections.removeValue(forKey: id)
        let task = activeTasks.removeValue(forKey: id)
        lock.unlock()
        task?.cancel()
    }

    private func receiveHeaders(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil || (data == nil && isComplete) {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }

            let terminator = Data("\r\n\r\n".utf8)
            guard let headerRange = accumulated.range(of: terminator) else {
                if accumulated.count > Self.maxHeaderBytes || isComplete {
                    self.sendRawResponse(
                        statusCode: 400,
                        headers: ["Content-Type": "application/json"],
                        body: Data("{\"error\":\"Malformed HTTP headers\"}".utf8),
                        on: connection
                    )
                    return
                }
                self.receiveHeaders(on: connection, buffer: accumulated)
                return
            }

            let headerData = accumulated[accumulated.startIndex..<headerRange.lowerBound]
            guard let headerString = String(data: headerData, encoding: .utf8) else {
                connection.cancel()
                return
            }
            let remainder = Data(accumulated[headerRange.upperBound...])
            self.parseAndReadBody(headerString: headerString, initialBody: remainder, on: connection)
        }
    }

    private func parseAndReadBody(headerString: String, initialBody: Data, on connection: NWConnection) {
        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            connection.cancel()
            return
        }
        let parts = requestLine.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2 else {
            connection.cancel()
            return
        }
        let method = String(parts[0])
        let rawTarget = String(parts[1])
        let path: String
        if let queryIndex = rawTarget.firstIndex(of: "?") {
            path = String(rawTarget[..<queryIndex])
        } else {
            path = rawTarget
        }

        var headers: [(name: String, value: String)] = []
        var contentLength = 0
        var isChunked = false

        for line in lines.dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let name = line[..<colonIndex].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            headers.append((name, value))
            let lowerName = name.lowercased()
            if lowerName == "content-length" {
                contentLength = Int(value) ?? 0
            } else if lowerName == "transfer-encoding", value.lowercased().contains("chunked") {
                isChunked = true
            }
        }

        if isChunked {
            receiveChunkedBody(
                on: connection,
                method: method,
                path: path,
                headers: headers,
                buffer: initialBody
            )
            return
        }

        if contentLength > Self.maxBodyBytes {
            sendRawResponse(
                statusCode: 413,
                headers: ["Content-Type": "application/json"],
                body: Data("{\"error\":\"Payload too large\"}".utf8),
                on: connection
            )
            return
        }

        if initialBody.count >= contentLength {
            let body = contentLength > 0 ? Data(initialBody.prefix(contentLength)) : nil
            dispatch(method: method, path: path, headers: headers, body: body, on: connection)
        } else {
            receiveFixedBody(
                on: connection,
                method: method,
                path: path,
                headers: headers,
                buffer: initialBody,
                expectedLength: contentLength
            )
        }
    }

    private func receiveFixedBody(
        on connection: NWConnection,
        method: String,
        path: String,
        headers: [(name: String, value: String)],
        buffer: Data,
        expectedLength: Int
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }
            if accumulated.count >= expectedLength {
                let body = Data(accumulated.prefix(expectedLength))
                self.dispatch(method: method, path: path, headers: headers, body: body, on: connection)
            } else if isComplete {
                connection.cancel()
            } else {
                self.receiveFixedBody(
                    on: connection,
                    method: method,
                    path: path,
                    headers: headers,
                    buffer: accumulated,
                    expectedLength: expectedLength
                )
            }
        }
    }

    private func receiveChunkedBody(
        on connection: NWConnection,
        method: String,
        path: String,
        headers: [(name: String, value: String)],
        buffer: Data
    ) {
        if let decoded = Self.decodeChunkedBody(buffer) {
            dispatch(method: method, path: path, headers: headers, body: decoded, on: connection)
            return
        }
        if buffer.count > Self.maxBodyBytes {
            sendRawResponse(
                statusCode: 413,
                headers: ["Content-Type": "application/json"],
                body: Data("{\"error\":\"Payload too large\"}".utf8),
                on: connection
            )
            return
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, error == nil else {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }
            if let decoded = Self.decodeChunkedBody(accumulated) {
                self.dispatch(method: method, path: path, headers: headers, body: decoded, on: connection)
            } else if isComplete {
                self.sendRawResponse(
                    statusCode: 400,
                    headers: ["Content-Type": "application/json"],
                    body: Data("{\"error\":\"Incomplete chunked body\"}".utf8),
                    on: connection
                )
            } else {
                self.receiveChunkedBody(
                    on: connection,
                    method: method,
                    path: path,
                    headers: headers,
                    buffer: accumulated
                )
            }
        }
    }

    private static func decodeChunkedBody(_ data: Data) -> Data? {
        let crlf = Data("\r\n".utf8)
        var result = Data()
        var index = data.startIndex

        while true {
            guard let sizeEnd = data.range(of: crlf, in: index..<data.endIndex) else {
                return nil
            }
            guard let sizeLine = String(data: data[index..<sizeEnd.lowerBound], encoding: .ascii) else {
                return nil
            }
            let sizeHex = sizeLine.split(separator: ";", maxSplits: 1).first?
                .trimmingCharacters(in: .whitespaces) ?? ""
            guard let chunkSize = Int(sizeHex, radix: 16), chunkSize >= 0 else {
                return nil
            }
            let chunkStart = sizeEnd.upperBound
            if chunkSize == 0 {
                let remaining = data[chunkStart...]
                if remaining.starts(with: crlf) || remaining.range(of: Data("\r\n\r\n".utf8)) != nil {
                    return result
                }
                return nil
            }
            guard let chunkEnd = data.index(chunkStart, offsetBy: chunkSize, limitedBy: data.endIndex),
                  let afterCRLF = data.index(chunkEnd, offsetBy: 2, limitedBy: data.endIndex) else {
                return nil
            }
            result.append(data[chunkStart..<chunkEnd])
            index = afterCRLF
        }
    }

    private func dispatch(
        method: String,
        path: String,
        headers: [(name: String, value: String)],
        body: Data?,
        on connection: NWConnection
    ) {
        let request = MCP.HTTPRequest(method: method, headerFields: headers, body: body, path: path)
        let task = Task {
            let response = await self.handler(request)
            await self.sendMCPResponse(response, on: connection)
        }
        lock.lock()
        let isActive = activeConnections[ObjectIdentifier(connection)] != nil
        if isActive {
            activeTasks[ObjectIdentifier(connection)] = task
        }
        lock.unlock()
        guard isActive else {
            task.cancel()
            return
        }
        cancelOnDisconnect(connection)
    }

    private func cancelOnDisconnect(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] _, _, isComplete, error in
            if isComplete || error != nil {
                connection.cancel()
            } else {
                self?.cancelOnDisconnect(connection)
            }
        }
    }

    private func sendMCPResponse(_ response: MCP.HTTPResponse, on connection: NWConnection) async {
        guard case .stream(let stream) = response.body else {
            let body = response.bodyData ?? Data()
            sendRawResponse(statusCode: response.statusCode, headers: response.headers, body: body, on: connection)
            return
        }
        defer { connection.cancel() }
        do {
            let head = Self.responseHead(statusCode: response.statusCode, headers: response.headers)
            try await Self.send(head, on: connection)
            for try await chunk in stream {
                try await Self.send(chunk, on: connection)
            }
        } catch {
            return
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

    private func sendRawResponse(
        statusCode: Int,
        headers: [String: String],
        body: Data,
        on connection: NWConnection
    ) {
        var headers = headers
        headers["Content-Length"] = String(body.count)
        var payload = Self.responseHead(statusCode: statusCode, headers: headers)
        payload.append(body)

        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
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
        default: "Internal Server Error"
        }
    }
}
