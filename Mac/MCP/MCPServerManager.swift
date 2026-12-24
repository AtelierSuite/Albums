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
    @ObservationIgnored private var stopServer: (() -> Void)?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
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
        self.authToken = Self.loadOrCreateToken(defaults: defaults)
        self.authorizedFolders = MCPAuthorizedFoldersStore.load()
    }

    func configure(navigation: NavigationManager, auth: AuthenticationManager) {
        self.navigation = navigation
        self.auth = auth
    }

    func startIfEnabled() {
        guard isEnabled else { return }
        start(alertIfNotNotified: true)
    }

    func start(alertIfNotNotified: Bool = false) {
        guard bridge == nil else { return }
        lastError = nil
        generation += 1
        let currentGeneration = generation
        let currentPort = port

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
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

        let server = Server(
            info: Implementation(name: "Albums", version: version, title: "Albums"),
            instructions: "Manage libraries, albums, and pics in Albums. Always prefer thumbnails before loading full images, and remember deletions are soft-deleted to Recently Deleted.",
            capabilities: .init(tools: .init())
        )
        let transport = StatelessHTTPServerTransport(validators: [
            OriginValidator.localhost(),
            MCPBearerTokenValidator(expectedToken: { [weak self] in await self?.authToken }),
            AcceptHeaderValidator(mode: .requiresJSON),
            ContentTypeValidator(),
            ProtocolVersionValidator()
        ])
        let serverStart = Task {
            await server.setHandler(for: ListTools.self) { _, _ in
                ListTools.Result(tools: MCPToolHandler.tools)
            }
            await server.setHandler(for: CallTool.self) { params, _ in
                await toolHandler.callTool(params)
            }
            try await server.start(transport: transport)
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
            do {
                try await serverStart.value
            } catch {
                return .error(statusCode: 500, .internalError(error.localizedDescription))
            }
            return await transport.handleRequest(request)
        }

        self.bridge = bridge
        stopServer = {
            Task {
                _ = await serverStart.result
                await server.stop()
            }
        }
        Task {
            await closing?.value
            guard generation == currentGeneration else { return }
            listen(on: bridge, generation: currentGeneration, alertIfNotNotified: alertIfNotNotified)
        }
    }

    private func listen(on bridge: MCPHTTPBridge, generation currentGeneration: Int, alertIfNotNotified: Bool) {
        let currentPort = port
        do {
            try bridge.start { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == currentGeneration else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.lastError = nil
                        let notified = await MCPNotifications.sendServerStarted(port: currentPort)
                        if !notified, alertIfNotNotified, self.generation == currentGeneration {
                            MCPNotifications.showRunningAlert(port: currentPort)
                        }
                    case .failed(let error), .waiting(let error):
                        self.lastError = error.localizedDescription
                        self.stop()
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }
        } catch {
            lastError = error.localizedDescription
            stop()
        }
    }

    func stop() {
        generation += 1
        if let bridge {
            bridge.stop()
            closing = Task { [closing] in
                await closing?.value
                await bridge.waitUntilClosed()
            }
        }
        bridge = nil
        stopServer?()
        stopServer = nil
        isRunning = false
        MCPNotifications.clearRunningNotification()
    }

    func regenerateToken() {
        let newToken = Self.generateToken()
        authToken = newToken
        Self.storeToken(newToken, defaults: defaults)
        bridge?.disconnectClients()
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

    private static func loadOrCreateToken(defaults: UserDefaults?) -> String {
        if let stored = MCPTokenKeychain.load(), !stored.isEmpty {
            return stored
        }
        if let legacy = defaults?.string(forKey: tokenKey), !legacy.isEmpty {
            storeToken(legacy, defaults: defaults)
            return legacy
        }
        let generated = generateToken()
        storeToken(generated, defaults: defaults)
        return generated
    }

    private static func storeToken(_ token: String, defaults: UserDefaults?) {
        if MCPTokenKeychain.save(token) {
            defaults?.removeObject(forKey: tokenKey)
        } else {
            defaults?.set(token, forKey: tokenKey)
        }
    }

    private static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

private struct MCPBearerTokenValidator: HTTPRequestValidator {
    let expectedToken: @Sendable () async -> String?

    func validate(_ request: MCP.HTTPRequest, context: HTTPValidationContext) async -> MCP.HTTPResponse? {
        guard let header = request.value(forHeader: HTTPHeaderName.authorization),
              header.hasPrefix("Bearer ") else {
            return .error(
                statusCode: 401,
                .invalidRequest("Missing Bearer token"),
                headers: [HTTPHeaderName.wwwAuthenticate: "Bearer"]
            )
        }
        let provided = String(header.dropFirst("Bearer ".count))
        guard let expected = await expectedToken(), constantTimeEqual(provided, expected) else {
            return .error(
                statusCode: 401,
                .invalidRequest("Invalid Bearer token"),
                headers: [HTTPHeaderName.wwwAuthenticate: "Bearer"]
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

private enum MCPTokenKeychain {

    private static let service = "com.tsubuzaki.IllustMate.mcp"
    private static let account = "MCPServerAuthToken"

    private static var baseQuery: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecUseDataProtectionKeychain: true
        ]
    }

    static func load() -> String? {
        var query = baseQuery
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String) -> Bool {
        let data = Data(token.utf8)
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData: data] as CFDictionary)
        if updateStatus == errSecSuccess { return true }
        guard updateStatus == errSecItemNotFound else { return false }
        var query = baseQuery
        query[kSecValueData] = data
        query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }
}
