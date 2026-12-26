import Foundation
@preconcurrency import SQLite

public enum BackupError: Error, Sendable {
    case destinationInaccessible
    case insufficientSpace(required: Int64, available: Int64)
    case originalUnavailable
    case sourceUnreadable
    case nothingRestored
}

public struct BackupPreflight: Sendable {
    public let count: Int
    public let bytes: Int64
    public let unavailablePicIDs: [String]

    public init(count: Int, bytes: Int64, unavailablePicIDs: [String]) {
        self.count = count
        self.bytes = bytes
        self.unavailablePicIDs = unavailablePicIDs
    }
}

extension DataActor {

    private struct BackupOriginal {
        public let id: String
        public let mediaType: Int
        public let path: String?
    }

    public func backupDatabase(to destinationDirectoryURL: URL, libraryName: String,
                               originalProvider: (@Sendable (String) async -> Data?)? = nil,
                               sizeProvider: (@Sendable (String) async -> Int64?)? = nil,
                               prefetch: (@Sendable ([String]) async -> Void)? = nil,
                               skipping: Set<String> = [],
                               progress: (@MainActor (Int, Int) -> Void)? = nil) async throws {
        guard destinationDirectoryURL.startAccessingSecurityScopedResource() else {
            throw BackupError.destinationInaccessible
        }
        defer { destinationDirectoryURL.stopAccessingSecurityScopedResource() }

        try await ensureFreeSpace(at: destinationDirectoryURL, sizeProvider: sizeProvider)

        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: destinationDirectoryURL.path) {
            try fileManager.createDirectory(at: destinationDirectoryURL, withIntermediateDirectories: true)
        }
        let destinationURL = Self.uniqueURL(
            in: destinationDirectoryURL, fileName: backupFileName(for: libraryName)
        )
        try snapshotDatabase(to: destinationURL)
        do {
            try await inlineOriginals(intoBackupAt: destinationURL,
                                      originalProvider: originalProvider,
                                      prefetch: prefetch, skipping: skipping, progress: progress)
        } catch {
            try? fileManager.removeItem(at: destinationURL)
            throw error
        }
    }

    private func snapshotDatabase(to url: URL) throws {
        // Copying Collection.db alone omits the -wal sidecar the database writes in WAL
        // mode; VACUUM INTO writes the full committed state as one self-contained file.
        let escapedPath = url.path.replacingOccurrences(of: "'", with: "''")
        try database.execute("VACUUM INTO '\(escapedPath)'")
    }

    public static func uniqueURL(in directory: URL, fileName: String) -> URL {
        let fileManager = FileManager.default
        var candidate = directory.appendingPathComponent(fileName)
        guard fileManager.fileExists(atPath: candidate.path) else { return candidate }
        let stem = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var suffix = 2
        repeat {
            let name = ext.isEmpty ? "\(stem) \(suffix)" : "\(stem) \(suffix).\(ext)"
            candidate = directory.appendingPathComponent(name)
            suffix += 1
        } while fileManager.fileExists(atPath: candidate.path)
        return candidate
    }

    public func ensureFreeSpace(at directory: URL,
                                sizeProvider: (@Sendable (String) async -> Int64?)?) async throws {
        let payload = await backupEstimate(sizeProvider: sizeProvider).bytes
        let required = Self.requiredFreeSpace(forBackupPayload: payload)
        let values = try? directory.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey
        ])
        let available = values?.volumeAvailableCapacityForImportantUsage
            ?? values?.volumeAvailableCapacity.map(Int64.init)
            ?? .max
        if available < required {
            throw BackupError.insufficientSpace(required: required, available: available)
        }
    }

    public func backupFileName(for libraryName: String, fileExtension: String = "pics") -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd-HHmmss"
        let timestamp = dateFormatter.string(from: Date())
        let sanitized = String(libraryName.map { char -> Character in
            let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
            return String(char).unicodeScalars.allSatisfy(invalid.contains) ? "_" : char
        })
        return "Backup-\(sanitized)-\(timestamp).\(fileExtension)"
    }

    private func inlineOriginals(intoBackupAt url: URL,
                                 originalProvider: (@Sendable (String) async -> Data?)?,
                                 prefetch: (@Sendable ([String]) async -> Void)?,
                                 skipping: Set<String>,
                                 progress: (@MainActor (Int, Int) -> Void)?) async throws {
        let backupDB = try Connection(url.path)
        _ = try? backupDB.execute("ALTER TABLE \"pics\" ADD COLUMN \"data\" BLOB")
        if try backupDB.run(picsTable.filter(picDateDeleted != nil).delete()) > 0 {
            try backupDB.vacuum()
        }
        let query = picsTable
            .filter(picData == nil || Expression<Bool?>(literal: "length(\"data\") = 0"))
            .select(picId, picMediaType, picFilePath)
        var work: [BackupOriginal] = []
        for row in try backupDB.safeRows(query) {
            work.append(BackupOriginal(id: row[picId],
                                       mediaType: (try? row.get(picMediaType)) ?? 0,
                                       path: (try? row.get(picFilePath)) ?? nil))
        }
        let total = work.count
        await progress?(0, total)
        await prefetch?(work.filter {
            !hasLocalOriginal(atRelativePath: $0.path) && !skipping.contains($0.id)
        }.map(\.id))
        for (index, item) in work.enumerated() {
            if skipping.contains(item.id) {
                try backupDB.run(picsTable.filter(picId == item.id).delete())
                await progress?(index + 1, total)
                continue
            }
            guard let blob = await originalBytes(picID: item.id,
                                                 filePath: item.path,
                                                 originalProvider: originalProvider) else {
                throw BackupError.originalUnavailable
            }
            let isVideo = item.mediaType == MediaType.video.rawValue
            try backupDB.run(picsTable.filter(picId == item.id).update(
                picData <- blob,
                picFilePath <- isVideo ? item.path : nil
            ))
            await progress?(index + 1, total)
        }
    }

    func hasLocalOriginal(atRelativePath path: String?) -> Bool {
        guard let path else { return false }
        return FileManager.default.fileExists(atPath: mediaFileURL(forRelativePath: path).path)
    }

    public func originalBytes(picID: String, filePath: String?,
                              originalProvider: (@Sendable (String) async -> Data?)?) async -> Data? {
        if let filePath,
           let data = try? Data(contentsOf: mediaFileURL(forRelativePath: filePath)),
           !data.isEmpty {
            return data
        }
        return await originalProvider?(picID)
    }

    public func backupEstimate(sizeProvider: (@Sendable (String) async -> Int64?)?,
                               availability: (@Sendable (String) async -> Bool)? = nil) async -> BackupPreflight {
        var bytes = fileSize(at: databaseURL)
        var unavailable: [String] = []
        var rows: [(id: String, path: String?)] = []
        let livePics = picsTable.filter(picDateDeleted == nil).select(picId, picFilePath)
        if let prepared = try? database.safeRows(livePics) {
            for row in prepared {
                rows.append((row[picId], (try? row.get(picFilePath)) ?? nil))
            }
        }
        for row in rows {
            if let path = row.path, hasLocalOriginal(atRelativePath: path) {
                bytes += fileSize(at: mediaFileURL(forRelativePath: path))
                continue
            }
            if let size = await sizeProvider?(row.id) { bytes += size }
            if let availability, await availability(row.id) == false {
                unavailable.append(row.id)
            }
        }
        return BackupPreflight(count: rows.count, bytes: bytes, unavailablePicIDs: unavailable)
    }

    public static func requiredFreeSpace(forBackupPayload payloadBytes: Int64) -> Int64 {
        payloadBytes + payloadBytes / 10 + 50_000_000
    }

    public func fileSize(at url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    @discardableResult
    public func importFromBackup(at url: URL, targetAlbumID: String?) throws -> Int {
        // A backup the system copies into the app instead of opening in place is
        // readable, but startAccessingSecurityScopedResource() still reports false.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }

        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw BackupError.sourceUnreadable
        }
        let foreignDB = try Connection(url.path)
        let imported: Int
        var alreadyPresent = 0
        if let targetAlbumID {
            imported = try importIntoAlbum(targetAlbumID, from: foreignDB)
        } else {
            (imported, alreadyPresent) = try mergeBackup(from: foreignDB)
        }
        notifyLocalMutation()
        guard imported + alreadyPresent > 0 else { throw BackupError.nothingRestored }
        return imported
    }

    // MARK: - Import strategies

    private func importIntoAlbum(_ targetAlbumID: String, from foreignDB: Connection) throws -> Int {
        var imported = 0
        var albumIDMap: [String: String] = [:]
        for foreignAlbum in try foreignDB.safeRows(albumsTable) {
            let oldID = (try? foreignAlbum.get(albumId)) ?? UUID().uuidString
            let newID = UUID().uuidString
            albumIDMap[oldID] = newID
            let oldParentID = try? foreignAlbum.get(albumParentId)
            let insert = albumsTable.insert(
                albumId <- newID,
                albumName <- (try? foreignAlbum.get(albumName)) ?? "",
                albumCoverPhoto <- (try? foreignAlbum.get(albumCoverPhoto)),
                albumParentId <- oldParentID == nil ? targetAlbumID : nil,
                albumDateCreated <- (try? foreignAlbum.get(albumDateCreated)) ?? Date.now.timeIntervalSince1970
            )
            if (try? database.run(insert)) != nil { imported += 1 }
        }
        for foreignAlbum in try foreignDB.safeRows(albumsTable) {
            let oldID = (try? foreignAlbum.get(albumId)) ?? ""
            guard let oldParentID = try? foreignAlbum.get(albumParentId),
                  let newID = albumIDMap[oldID],
                  let newParentID = albumIDMap[oldParentID] else { continue }
            _ = try? database.run(albumsTable.filter(albumId == newID)
                .update(albumParentId <- newParentID))
        }
        for foreignPrefs in foreignPreferences(in: foreignDB) {
            guard let newID = albumIDMap[foreignPrefs.albumID] else { continue }
            var prefs = foreignPrefs
            prefs.albumID = newID
            insertPreferencesForMigration(prefs)
        }
        for foreignPic in try foreignDB.safeRows(picsTable) {
            let oldAlbumID = try? foreignPic.get(picAlbumId)
            let mappedAlbumID = oldAlbumID.flatMap { albumIDMap[$0] } ?? targetAlbumID
            if importForeignPic(foreignPic, newID: UUID().uuidString, albumID: mappedAlbumID) {
                imported += 1
            }
        }
        return imported
    }

    private func mergeBackup(from foreignDB: Connection) throws -> (imported: Int, alreadyPresent: Int) {
        var imported = 0
        var alreadyPresent = 0
        for foreignAlbum in try foreignDB.safeRows(albumsTable) {
            let insert = albumsTable.insert(or: .ignore,
                albumId <- (try? foreignAlbum.get(albumId)) ?? UUID().uuidString,
                albumName <- (try? foreignAlbum.get(albumName)) ?? "",
                albumCoverPhoto <- (try? foreignAlbum.get(albumCoverPhoto)),
                albumParentId <- (try? foreignAlbum.get(albumParentId)),
                albumDateCreated <- (try? foreignAlbum.get(albumDateCreated)) ?? Date.now.timeIntervalSince1970
            )
            guard (try? database.run(insert)) != nil else { continue }
            if database.changes > 0 { imported += 1 } else { alreadyPresent += 1 }
        }
        for prefs in foreignPreferences(in: foreignDB) {
            insertPreferencesForMigration(prefs)
        }
        for foreignPic in try foreignDB.safeRows(picsTable) {
            let id = (try? foreignPic.get(picId)) ?? UUID().uuidString
            if let existing = try database.pluck(picsTable.filter(picId == id)
                .select(picDateDeleted, picAlbumId, picFilePath, picMediaType)) {
                if try existing.get(picDateDeleted) != nil {
                    try restoreTrashedPic(id: id, existing: existing, from: foreignPic)
                    imported += 1
                } else {
                    alreadyPresent += 1
                }
                continue
            }
            let albumID = try? foreignPic.get(picAlbumId)
            if importForeignPic(foreignPic, newID: id, albumID: albumID) { imported += 1 }
        }
        return (imported, alreadyPresent)
    }

    private func foreignPreferences(in foreignDB: Connection) -> [AlbumPreferences] {
        ((try? foreignDB.safeRows(preferencesTable)) ?? []).compactMap { row in
            (try? row.get(prefAlbumId)).map { albumPreferences(from: row, albumID: $0) }
        }
    }

    private func restoreTrashedPic(id: String, existing: Row, from row: Row) throws {
        let query = picsTable.filter(picId == id && picDateDeleted != nil)
        var setters: [Setter] = [picDateDeleted <- nil, syncDirty <- true, syncLastModified <- syncTimestamp]
        if let albumID = try existing.get(picAlbumId), existingAlbumIDs(among: [albumID]).isEmpty {
            setters.append(picAlbumId <- nil)
        }
        let path = try existing.get(picFilePath)
        let size = path.map { fileSize(at: mediaFileURL(forRelativePath: $0)) } ?? 0
        if size == 0 {
            guard try existing.get(picMediaType) == ((try? row.get(picMediaType)) ?? 0) else {
                throw BackupError.sourceUnreadable
            }
            guard let restoredPath = storeBackupOriginal(row, id: id) else { throw BackupError.originalUnavailable }
            setters += [picFilePath <- restoredPath, syncOriginalSynced <- false]
        }
        guard try database.run(query.update(setters)) == 1 else { throw BackupError.nothingRestored }
    }

    private func storeBackupOriginal(_ row: Row, id: String) -> String? {
        guard let blob = try? row.get(picData), !blob.isEmpty else { return nil }
        if (try? row.get(picMediaType)) == MediaType.video.rawValue {
            let ext = (try? row.get(picFilePath)).map { ($0 as NSString).pathExtension } ?? ""
            return saveVideoFile(blob, id: id, fileExtension: ext.isEmpty ? "mov" : ext)
        }
        return saveImageFile(blob, id: id)
    }

    @discardableResult
    private func importForeignPic(_ row: Row, newID: String, albumID: String?) -> Bool {
        let mediaType = (try? row.get(picMediaType)) ?? 0
        guard let relativePath = storeBackupOriginal(row, id: newID) else { return false }
        let insert = picsTable.insert(or: .ignore,
            picId <- newID,
            picName <- (try? row.get(picName)) ?? Pic.newFilename(),
            picAlbumId <- albumID,
            picDateAdded <- (try? row.get(picDateAdded)) ?? Date.now.timeIntervalSince1970,
            picThumbnailData <- (try? row.get(picThumbnailData)),
            picMediaType <- mediaType,
            picDuration <- (try? row.get(picDuration)) ?? nil,
            picFilePath <- relativePath,
            picPinnedAt <- (try? row.get(picPinnedAt)) ?? nil
        )
        guard (try? database.run(insert)) != nil else {
            deleteMediaFile(atRelativePath: relativePath)
            return false
        }
        return true
    }
}
