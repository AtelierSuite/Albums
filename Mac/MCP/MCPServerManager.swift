import Engine
import Foundation
import MCP
import Security

@MainActor
@Observable
final class MCPServerManager {

    private static let suiteName = "group.com.tsubuzaki.IllustMate"
    private static let enabledKey = "MCPServerEnabled"
    private static let readOnlyKey = "MCPServerReadOnly"
    private static let portKey = "MCPServerPort"
    private static let tokenKey = "MCPServerAuthToken"
    static let defaultPort: UInt16 = 1694

    var isEnabled: Bool {
        didSet {
            defaults?.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled {
                start()
            } else {
                stop()
            }
        }
    }

    var isReadOnly: Bool {
        didSet {
            defaults?.set(isReadOnly, forKey: Self.readOnlyKey)
        }
    }

    var port: UInt16 {
        didSet {
            defaults?.set(Int(port), forKey: Self.portKey)
        }
    }

    private(set) var isRunning: Bool = false
    private(set) var lastError: String?
    private(set) var authToken: String
    private(set) var authorizedFolders: [MCPAuthorizedFolder]

    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var bridge: MCPHTTPBridge?
    @ObservationIgnored private var transport: StatelessHTTPServerTransport?
    @ObservationIgnored private var server: Server?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private weak var navigation: NavigationManager?
    @ObservationIgnored private weak var auth: AuthenticationManager?

    var endpointURLString: String {
        "http://127.0.0.1:\(port)/mcp"
    }

    var clientConfigJSON: String {
        let config: [String: Any] = [
            "mcpServers": [
                "albums": [
                    "url": endpointURLString,
                    "headers": [
                        "Authorization": "Bearer \(authToken)"
                    ]
                ]
            ]
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: config,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ),
        let text = String(data: data, encoding: .utf8) else {
            return ""
        }
        return text
    }

    init() {
        let defaults = UserDefaults(suiteName: Self.suiteName)
        self.defaults = defaults
        self.isEnabled = defaults?.bool(forKey: Self.enabledKey) ?? false
        self.isReadOnly = defaults?.bool(forKey: Self.readOnlyKey) ?? false
        let storedPort = defaults?.integer(forKey: Self.portKey) ?? 0
        self.port = (1024...65535).contains(storedPort) ? UInt16(storedPort) : Self.defaultPort
        if let existing = defaults?.string(forKey: Self.tokenKey), !existing.isEmpty {
            self.authToken = existing
        } else {
            let generated = Self.generateToken()
            defaults?.set(generated, forKey: Self.tokenKey)
            self.authToken = generated
        }
        self.authorizedFolders = MCPAuthorizedFoldersStore.load()
    }

    func configure(navigation: NavigationManager, auth: AuthenticationManager) {
        self.navigation = navigation
        self.auth = auth
    }

    func startIfEnabled() {
        guard isEnabled else { return }
        start()
    }

    func start() {
        guard bridge == nil, startTask == nil else { return }
        lastError = nil

        let currentToken = authToken
        let currentPort = port

        startTask = Task { [weak self] in
            guard let self else { return }
            let pipeline = StandardValidationPipeline(validators: [
                OriginValidator.localhost(),
                MCPBearerTokenValidator(expectedToken: currentToken),
                AcceptHeaderValidator(mode: .jsonOnly),
                ContentTypeValidator(),
                ProtocolVersionValidator()
            ])
            let transport = StatelessHTTPServerTransport(validationPipeline: pipeline)
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
            let server = Server(
                name: "Albums",
                version: version,
                title: "Albums",
                instructions: "Manage libraries, albums, and pics in Albums. Always prefer thumbnails before loading full images, and remember deletions are soft-deleted to Recently Deleted.",
                capabilities: .init(tools: .init(listChanged: false))
            )

            let toolHandler = MCPToolHandler(
                isReadOnly: { [weak self] in
                    await MainActor.run { self?.isReadOnly ?? true }
                },
                authorizedFolders: { [weak self] in
                    await MainActor.run { self?.authorizedFolders ?? [] }
                },
                onMutation: { [weak self] invalidatedAlbumIDs in
                    await MainActor.run {
                        for albumID in invalidatedAlbumIDs {
                            AlbumCoverCache.shared.removeImages(forAlbumID: albumID)
                        }
                        self?.navigation?.signalDataChanged()
                    }
                }
            )

            await server.withMethodHandler(ListTools.self) { _ in
                ListTools.Result(tools: MCPToolHandler.tools)
            }
            await server.withMethodHandler(CallTool.self) { params in
                await toolHandler.callTool(params)
            }

            do {
                try await server.start(transport: transport)
            } catch {
                self.lastError = error.localizedDescription
                self.startTask = nil
                return
            }

            let bridge = MCPHTTPBridge(port: currentPort) { [weak self] request in
                guard request.path == "/mcp" else {
                    return .error(statusCode: 404, .invalidRequest("Not Found"))
                }
                let isLocked = await MainActor.run { [weak self] in
                    guard let self else { return true }
                    return AppLockController.isEnabled && !(self.auth?.isUnlocked ?? false)
                }
                if isLocked {
                    return .error(statusCode: 403, .invalidRequest("Albums is locked"))
                }
                return await transport.handleRequest(request)
            }

            do {
                try bridge.start { [weak self] state in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            self.isRunning = true
                            self.lastError = nil
                            await MCPNotifications.sendServerStarted(port: currentPort)
                        case .failed(let error):
                            self.lastError = error.localizedDescription
                            self.stop()
                        case .cancelled:
                            self.isRunning = false
                        default:
                            break
                        }
                    }
                }
                self.server = server
                self.transport = transport
                self.bridge = bridge
                self.startTask = nil
            } catch {
                await server.stop()
                self.lastError = error.localizedDescription
                self.startTask = nil
            }
        }
    }

    func stop() {
        startTask?.cancel()
        startTask = nil
        bridge?.stop()
        bridge = nil
        let currentServer = server
        server = nil
        transport = nil
        isRunning = false
        MCPNotifications.clearRunningNotification()
        if let currentServer {
            Task { await currentServer.stop() }
        }
    }

    func regenerateToken() {
        let newToken = Self.generateToken()
        authToken = newToken
        defaults?.set(newToken, forKey: Self.tokenKey)
        if isRunning {
            stop()
            start()
        }
    }

    func addAuthorizedFolder(_ url: URL) {
        do {
            let folder = try MCPAuthorizedFoldersStore.makeFolder(from: url)
            if !authorizedFolders.contains(where: { $0.id == folder.id }) {
                authorizedFolders.append(folder)
                authorizedFolders.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                MCPAuthorizedFoldersStore.save(authorizedFolders)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func removeAuthorizedFolder(_ folder: MCPAuthorizedFolder) {
        authorizedFolders.removeAll { $0.id == folder.id }
        MCPAuthorizedFoldersStore.save(authorizedFolders)
    }

    private static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

private struct MCPBearerTokenValidator: HTTPRequestValidator {
    let expectedToken: String

    func validate(_ request: MCP.HTTPRequest, context: HTTPValidationContext) -> MCP.HTTPResponse? {
        guard let header = request.header(HTTPHeaderName.authorization),
              header.hasPrefix("Bearer ") else {
            return .error(
                statusCode: 401,
                .invalidRequest("Missing Bearer token"),
                extraHeaders: [HTTPHeaderName.wwwAuthenticate: "Bearer"]
            )
        }
        let provided = String(header.dropFirst("Bearer ".count))
        guard constantTimeEqual(provided, expectedToken) else {
            return .error(
                statusCode: 401,
                .invalidRequest("Invalid Bearer token"),
                extraHeaders: [HTTPHeaderName.wwwAuthenticate: "Bearer"]
            )
        }
        return nil
    }

    private func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let lhsBytes = Array(lhs.utf8)
        let rhsBytes = Array(rhs.utf8)
        guard lhsBytes.count == rhsBytes.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(lhsBytes, rhsBytes) {
            diff |= a ^ b
        }
        return diff == 0
    }
}
