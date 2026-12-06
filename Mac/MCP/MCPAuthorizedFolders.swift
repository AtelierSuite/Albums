import Foundation

struct MCPAuthorizedFolder: Identifiable, Hashable, Sendable {
    let id: String
    let path: String
    let bookmarkData: Data
}

enum MCPAuthorizedFoldersStore {

    private static let defaultsKey = "MCPAuthorizedFolders"
    private static let suiteName = "group.com.tsubuzaki.IllustMate"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: suiteName)
    }

    static func load() -> [MCPAuthorizedFolder] {
        guard let rawEntries = defaults?.array(forKey: defaultsKey) as? [Data] else { return [] }
        var folders: [MCPAuthorizedFolder] = []
        var seenPaths = Set<String>()
        for data in rawEntries {
            var isStale = false
            guard let url = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) else { continue }
            let standardized = url.standardizedFileURL.path
            guard seenPaths.insert(standardized).inserted else { continue }
            let bookmark: Data
            if isStale, let refreshed = try? url.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                bookmark = refreshed
            } else {
                bookmark = data
            }
            folders.append(MCPAuthorizedFolder(id: standardized, path: standardized, bookmarkData: bookmark))
        }
        return folders
    }

    static func save(_ folders: [MCPAuthorizedFolder]) {
        defaults?.set(folders.map(\.bookmarkData), forKey: defaultsKey)
    }

    static func makeFolder(from url: URL) throws -> MCPAuthorizedFolder {
        let standardized = url.standardizedFileURL
        let bookmark = try standardized.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        return MCPAuthorizedFolder(id: standardized.path, path: standardized.path, bookmarkData: bookmark)
    }

    static func withAccess<T>(
        to rawPath: String,
        authorizedFolders: [MCPAuthorizedFolder],
        _ body: (URL) async throws -> T
    ) async throws -> T {
        let home = realHomeDirectory
        let expanded: String
        if rawPath == "~" {
            expanded = home
        } else if rawPath.hasPrefix("~/") {
            expanded = home + rawPath.dropFirst()
        } else {
            expanded = rawPath
        }
        let targetURL = URL(fileURLWithPath: expanded).standardizedFileURL
        let targetPath = targetURL.path

        let picturesPath = URL(fileURLWithPath: home).appendingPathComponent("Pictures").standardizedFileURL.path
        if isPath(targetPath, inside: picturesPath) {
            return try await body(targetURL)
        }

        for folder in authorizedFolders where isPath(targetPath, inside: folder.path) {
            var isStale = false
            guard let folderURL = try? URL(
                resolvingBookmarkData: folder.bookmarkData,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) else { continue }
            guard folderURL.startAccessingSecurityScopedResource() else { continue }
            defer { folderURL.stopAccessingSecurityScopedResource() }
            return try await body(targetURL)
        }

        throw MCPFolderAccessError.notAuthorized(targetPath)
    }

    // NSHomeDirectory() and ~ expansion point into the sandbox container, not the user's real home.
    private static var realHomeDirectory: String {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            return String(cString: directory)
        }
        return NSHomeDirectory()
    }

    private static func isPath(_ path: String, inside directory: String) -> Bool {
        if path == directory { return true }
        let prefix = directory.hasSuffix("/") ? directory : directory + "/"
        return path.hasPrefix(prefix)
    }
}

enum MCPFolderAccessError: LocalizedError, Sendable {
    case notAuthorized(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized(let path):
            "Path is outside ~/Pictures and authorized MCP import folders: \(path). Add the folder in Albums Settings > MCP."
        }
    }
}
