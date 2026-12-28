import Foundation

public final class PicLibrary: Identifiable, Hashable, @unchecked Sendable {
    public static let defaultID = "__default__"

    #if DEBUG && ATELIER_SCREENSHOTS && (targetEnvironment(simulator) || os(macOS))
    #if os(macOS)
    public static var screenshotFolder: URL {
        let defaults = UserDefaults.standard
        guard let token = defaults.string(forKey: "ScreenshotRun"), let run = UUID(uuidString: token),
              let language = defaults.string(forKey: "ScreenshotLanguage"), ["en", "ja"].contains(language),
              defaults.string(forKey: "AtelierCaptureRoot") == run.uuidString,
              Bundle.main.object(forInfoDictionaryKey: "AtelierScreenshotBuild") as? Bool == true else {
            preconditionFailure("Use capture-mac.sh")
        }
        return URL.downloadsDirectory.appending(path: run.uuidString).appending(path: language)
    }
    #endif

    private static let sampleDirectory: URL = {
        precondition(Bundle.main.object(forInfoDictionaryKey: "AtelierScreenshotBuild") as? Bool == true)
        #if os(macOS)
        let url = screenshotFolder.appending(path: "Database")
        #else
        guard let token = UserDefaults.standard.string(forKey: "ScreenshotRun"),
              let run = UUID(uuidString: token) else { preconditionFailure("Use capture.sh") }
        let url = URL.cachesDirectory.appending(path: "AlbumScreenshots").appending(path: run.uuidString)
        #endif
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    #endif

    static var storageDirectory: URL? {
        #if DEBUG && ATELIER_SCREENSHOTS && (targetEnvironment(simulator) || os(macOS))
        sampleDirectory
        #else
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.tsubuzaki.IllustMate")
        #endif
    }

    public static var persistedCurrentID: String {
        UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")?
            .string(forKey: "CurrentCollectionID") ?? defaultID
    }

    public var id: String
    public var name: String
    public var syncEnabled: Bool

    public var isDefault: Bool { id == Self.defaultID }

    public init(id: String = PicLibrary.defaultID, name: String = "", syncEnabled: Bool = false) {
        self.id = id
        self.name = name
        self.syncEnabled = syncEnabled
    }

    public static func == (lhs: PicLibrary, rhs: PicLibrary) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(name)
    }

    public static func databaseURL(fileName: String, collectionID: String) -> URL {
        let fileManager = FileManager.default
        guard let appGroupURL = PicLibrary.storageDirectory else {
            fatalError()
        }
        guard collectionID != defaultID else { return appGroupURL.appendingPathComponent(fileName) }
        let folderURL = appGroupURL.appendingPathComponent(collectionID)
        try? fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
        return folderURL.appendingPathComponent(fileName)
    }

    public static func newID() -> String {
        let digits = String(format: "%08d", Int.random(in: 0...99_999_999))
        let chars = "abcdefghijklmnopqrstuvwxyz0123456789"
        let alphanumeric = String((0..<4).map { _ in chars.randomElement()! })
        return "\(digits)-\(alphanumeric)"
    }
}
