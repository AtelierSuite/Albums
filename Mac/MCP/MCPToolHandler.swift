import AppKit
import AVFoundation
import Engine
import Foundation
import ImageIO
import MCP
import UniformTypeIdentifiers

struct MCPToolHandler: Sendable {

    let isReadOnly: @Sendable () async -> Bool
    let authorizedFolders: @Sendable () async -> [MCPAuthorizedFolder]
    let onMutation: @Sendable ([String]) async -> Void

    private static let maxImportBytes = 50 * 1024 * 1024
    private static let maxVideoImportBytes = 2 * 1024 * 1024 * 1024
    private static let mutatingTools: Set<String> = [
        "import_pic", "import_from_path", "import_folder",
        "create_album", "rename_album", "move_album",
        "move_pics", "rename_pic", "pin_pics", "set_album_cover",
        "trash_pics", "restore_pics", "delete_album"
    ]

    func callTool(_ params: CallTool.Parameters) async -> CallTool.Result {
        let args = params.arguments ?? [:]
        if Self.mutatingTools.contains(params.name), await isReadOnly() {
            return errorResult("MCP server is currently in read-only mode.")
        }

        do {
            switch params.name {
            case "list_libraries":
                return try await handleListLibraries()
            case "list_albums":
                return try await handleListAlbums(args)
            case "list_pics":
                return try await handleListPics(args)
            case "search_library":
                return try await handleSearchLibrary(args)
            case "list_recently_deleted":
                return try await handleListRecentlyDeleted(args)
            case "get_pic_thumbnail":
                return try await handleGetPicThumbnail(args)
            case "get_pic_image":
                return try await handleGetPicImage(args)
            case "import_pic":
                return try await handleImportPic(args)
            case "import_from_path":
                return try await handleImportFromPath(args)
            case "import_folder":
                return try await handleImportFolder(args)
            case "create_album":
                return try await handleCreateAlbum(args)
            case "rename_album":
                return try await handleRenameAlbum(args)
            case "move_album":
                return try await handleMoveAlbum(args)
            case "move_pics":
                return try await handleMovePics(args)
            case "rename_pic":
                return try await handleRenamePic(args)
            case "pin_pics":
                return try await handlePinPics(args)
            case "set_album_cover":
                return try await handleSetAlbumCover(args)
            case "trash_pics":
                return try await handleTrashPics(args)
            case "restore_pics":
                return try await handleRestorePics(args)
            case "delete_album":
                return try await handleDeleteAlbum(args)
            default:
                return errorResult("Unknown tool: \(params.name)")
            }
        } catch {
            return errorResult(error.localizedDescription)
        }
    }

    private func resolveDataActor(_ args: [String: Value]) async throws -> (libraryID: String, actor: DataActor) {
        if let requestedID = args["library_id"]?.stringValue, !requestedID.isEmpty {
            guard await LibrariesActor.shared.library(for: requestedID) != nil else {
                throw MCPToolError.notFound("Library not found: \(requestedID)")
            }
            return (requestedID, DataActor.instance(for: requestedID))
        }
        let current = DataActor.shared
        return (current.collectionID, current)
    }

    private func handleListLibraries() async throws -> CallTool.Result {
        let libraries = await LibrariesActor.shared.allLibraries()
        let currentID = DataActor.shared.collectionID
        let items: [[String: Any]] = libraries.map { library in
            [
                "id": library.id,
                "name": library.name.isEmpty && library.isDefault ? "Default" : library.name,
                "is_default": library.isDefault,
                "sync_enabled": library.syncEnabled,
                "is_current": library.id == currentID
            ]
        }
        return try jsonResult([
            "current_library_id": currentID,
            "libraries": items
        ])
    }

    private func handleListAlbums(_ args: [String: Value]) async throws -> CallTool.Result {
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let parentID = optionalNonEmptyString(args["parent_album_id"])
        let recursive = args["recursive"]?.boolValue ?? false
        let sort = parseAlbumSort(args["sort"]?.stringValue)

        let parentAlbum: Album?
        if let parentID {
            guard let found = await dataActor.album(for: parentID) else {
                throw MCPToolError.notFound("Album not found: \(parentID)")
            }
            parentAlbum = found
        } else {
            parentAlbum = nil
        }

        let albums: [Album]
        if recursive {
            if let parentID {
                let descendants = await dataActor.descendantAlbums(ofAlbumWithID: parentID)
                albums = await dataActor.sortAlbum(descendants, sortedBy: sort)
            } else {
                albums = try await dataActor.albumsWithCounts(sortedBy: sort)
            }
        } else {
            albums = try await dataActor.albumsWithCounts(in: parentAlbum, sortedBy: sort)
        }

        return try jsonResult([
            "library_id": libraryID,
            "parent_album_id": parentID as Any,
            "count": albums.count,
            "albums": albums.map(Self.albumDict)
        ])
    }

    private func handleListPics(_ args: [String: Value]) async throws -> CallTool.Result {
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let albumID = optionalNonEmptyString(args["album_id"])
        let offset = max(args["offset"]?.intValue ?? 0, 0)
        let limit = min(max(args["limit"]?.intValue ?? 60, 1), 200)
        let sort = args["sort"]?.stringValue ?? "date_desc"

        let album: Album?
        if let albumID {
            guard let found = await dataActor.album(for: albumID) else {
                throw MCPToolError.notFound("Album not found: \(albumID)")
            }
            album = found
        } else {
            album = nil
        }

        let totalCount = await dataActor.picCount(in: album)
        let pics: [Pic]
        switch sort {
        case "date_asc":
            pics = try await dataActor.picSkeletons(in: album, order: .forward, limit: limit, offset: offset)
        case "name_asc":
            let all = try await dataActor.picSkeletonsByName(in: album, order: .forward)
            pics = Array(all.dropFirst(offset).prefix(limit))
        case "name_desc":
            let all = try await dataActor.picSkeletonsByName(in: album, order: .reverse)
            pics = Array(all.dropFirst(offset).prefix(limit))
        default:
            pics = try await dataActor.picSkeletons(in: album, order: .reverse, limit: limit, offset: offset)
        }

        return try jsonResult([
            "library_id": libraryID,
            "album_id": albumID as Any,
            "offset": offset,
            "limit": limit,
            "total_count": totalCount,
            "pics": pics.map(Self.picDict)
        ])
    }

    private func handleSearchLibrary(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let query = optionalNonEmptyString(args["query"]) else {
            throw MCPToolError.invalidArgument("query is required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let albumLimit = min(max(args["album_limit"]?.intValue ?? 50, 1), 200)
        let picLimit = min(max(args["pic_limit"]?.intValue ?? 100, 1), 200)

        let results = try await dataActor.searchLibrary(matching: query, albumLimit: albumLimit, picLimit: picLimit)
        return try jsonResult([
            "library_id": libraryID,
            "query": query,
            "albums": results.albums.map(Self.albumDict),
            "pics": results.pics.map(Self.picDict)
        ])
    }

    private func handleListRecentlyDeleted(_ args: [String: Value]) async throws -> CallTool.Result {
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let offset = max(args["offset"]?.intValue ?? 0, 0)
        let limit = min(max(args["limit"]?.intValue ?? 60, 1), 200)

        let all = try await dataActor.recentlyDeletedPics()
        let page = Array(all.dropFirst(offset).prefix(limit))
        return try jsonResult([
            "library_id": libraryID,
            "offset": offset,
            "limit": limit,
            "total_count": all.count,
            "pics": page.map(Self.picDict)
        ])
    }

    private func handleGetPicThumbnail(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let picID = optionalNonEmptyString(args["pic_id"]) else {
            throw MCPToolError.invalidArgument("pic_id is required.")
        }
        let (_, dataActor) = try await resolveDataActor(args)
        guard let pic = await dataActor.pic(forID: picID) else {
            throw MCPToolError.notFound("Pic not found: \(picID)")
        }
        let thumbnail: Data?
        if let existing = pic.thumbnailData {
            thumbnail = existing
        } else {
            thumbnail = await dataActor.thumbnailData(forPicWithID: picID)
        }
        guard let data = thumbnail else {
            throw MCPToolError.notFound("Thumbnail not available for pic: \(picID)")
        }

        let meta = try encodeJSONString(Self.picDict(pic))
        return CallTool.Result(content: [
            .text(text: meta, annotations: nil, _meta: nil),
            .image(data: data.base64EncodedString(), mimeType: "image/jpeg", annotations: nil, _meta: nil)
        ])
    }

    private func handleGetPicImage(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let picID = optionalNonEmptyString(args["pic_id"]) else {
            throw MCPToolError.invalidArgument("pic_id is required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        guard let pic = await dataActor.pic(forID: picID) else {
            throw MCPToolError.notFound("Pic not found: \(picID)")
        }
        let maxDimension = max(args["max_dimension"]?.intValue ?? 1024, 0)

        var imageData = await dataActor.imageData(forPicWithID: picID)
        if imageData == nil {
            let materialized = await OriginalsManager.shared.materializeOriginal(picID: picID, in: libraryID)
            if materialized {
                imageData = await dataActor.imageData(forPicWithID: picID)
            }
        }
        if imageData == nil {
            if let existing = pic.thumbnailData {
                imageData = existing
            } else {
                imageData = await dataActor.thumbnailData(forPicWithID: picID)
            }
        }
        guard let rawData = imageData else {
            throw MCPToolError.notFound("Image data not available for pic: \(picID)")
        }

        let finalData: Data
        let mimeType: String
        if maxDimension > 0, let resized = Self.downscaledJPEG(rawData, maxDimension: maxDimension) {
            finalData = resized
            mimeType = "image/jpeg"
        } else {
            finalData = rawData
            mimeType = HTTPRequestParser.detectImageContentType(rawData)
        }

        let meta = try encodeJSONString(Self.picDict(pic))
        return CallTool.Result(content: [
            .text(text: meta, annotations: nil, _meta: nil),
            .image(data: finalData.base64EncodedString(), mimeType: mimeType, annotations: nil, _meta: nil)
        ])
    }

    private func handleImportPic(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let data = decodeBase64Argument(args["data_base64"]) else {
            throw MCPToolError.invalidArgument("data_base64 must be valid base64 or a data URL.")
        }
        guard data.count <= Self.maxImportBytes else {
            throw MCPToolError.invalidArgument("Image exceeds maximum size of 50 MB.")
        }
        guard PlatformImage(data: data) != nil else {
            throw MCPToolError.invalidArgument("Decoded bytes are not a valid image.")
        }

        let (libraryID, dataActor) = try await resolveDataActor(args)
        let albumID = optionalNonEmptyString(args["album_id"])
        let albumName = try await validateAlbum(albumID, in: dataActor)
        let skipDuplicates = args["skip_duplicates"]?.boolValue ?? false

        if skipDuplicates, await isDuplicateImage(data, inLibrary: libraryID, albumID: albumID, albumName: albumName) {
            return try jsonResult([
                "imported": false,
                "skipped_duplicate": true
            ])
        }

        let name = optionalNonEmptyString(args["name"]) ?? Pic.newFilename()
        guard let picID = await dataActor.createPic(name, data: data, inAlbumWithID: albumID) else {
            throw MCPToolError.operationFailed("Failed to save image.")
        }
        await onMutation(albumID.map { [$0] } ?? [])

        return try jsonResult([
            "imported": true,
            "pic_id": picID,
            "name": name,
            "library_id": libraryID,
            "album_id": albumID as Any
        ])
    }

    private func handleImportFromPath(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let rawPath = optionalNonEmptyString(args["path"]) else {
            throw MCPToolError.invalidArgument("path is required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let albumID = optionalNonEmptyString(args["album_id"])
        let albumName = try await validateAlbum(albumID, in: dataActor)
        let skipDuplicates = args["skip_duplicates"]?.boolValue ?? false
        let customName = optionalNonEmptyString(args["name"])
        let folders = await authorizedFolders()

        let result = try await MCPAuthorizedFoldersStore.withAccess(to: rawPath, authorizedFolders: folders) { fileURL in
            try await importSingleFile(
                at: fileURL,
                customName: customName,
                libraryID: libraryID,
                albumID: albumID,
                albumName: albumName,
                skipDuplicates: skipDuplicates,
                dataActor: dataActor
            )
        }

        if result.picID != nil {
            await onMutation(albumID.map { [$0] } ?? [])
        }

        var response: [String: Any] = [
            "imported": result.picID != nil,
            "skipped_duplicate": result.skippedDuplicate,
            "library_id": libraryID,
            "album_id": albumID as Any
        ]
        if let picID = result.picID {
            response["pic_id"] = picID
            response["name"] = result.name
            response["media_type"] = result.mediaType
        }
        return try jsonResult(response)
    }

    private func handleImportFolder(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let rawPath = optionalNonEmptyString(args["path"]) else {
            throw MCPToolError.invalidArgument("path is required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let rootAlbumID = optionalNonEmptyString(args["album_id"])
        let rootAlbumName = try await validateAlbum(rootAlbumID, in: dataActor)
        let recursive = args["recursive"]?.boolValue ?? false
        let createSubalbums = args["create_subalbums"]?.boolValue ?? true
        let skipDuplicates = args["skip_duplicates"]?.boolValue ?? false
        let folders = await authorizedFolders()

        let summary = try await MCPAuthorizedFoldersStore.withAccess(to: rawPath, authorizedFolders: folders) { folderURL in
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folderURL.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw MCPToolError.invalidArgument("Path is not a directory: \(folderURL.path)")
            }
            return try await importDirectory(
                at: folderURL,
                libraryID: libraryID,
                destinationAlbumID: rootAlbumID,
                destinationAlbumName: rootAlbumName,
                recursive: recursive,
                createSubalbums: createSubalbums,
                skipDuplicates: skipDuplicates,
                dataActor: dataActor
            )
        }

        if summary.importedCount > 0 || summary.createdAlbumCount > 0 {
            await onMutation(Array(summary.touchedAlbumIDs))
        }

        return try jsonResult([
            "library_id": libraryID,
            "imported_count": summary.importedCount,
            "skipped_duplicate_count": summary.skippedDuplicateCount,
            "skipped_unsupported_count": summary.skippedUnsupportedCount,
            "created_album_count": summary.createdAlbumCount,
            "failed_count": summary.failures.count,
            "failures": Array(summary.failures.prefix(50)),
            "pic_ids": summary.importedPicIDs
        ])
    }

    private func handleCreateAlbum(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let name = optionalNonEmptyString(args["name"]) else {
            throw MCPToolError.invalidArgument("name is required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let parentID = optionalNonEmptyString(args["parent_album_id"])
        if let parentID {
            guard await dataActor.album(for: parentID) != nil else {
                throw MCPToolError.notFound("Parent album not found: \(parentID)")
            }
        }
        let album = await dataActor.createAlbum(name, parentAlbumID: parentID)
        await onMutation(parentID.map { [$0] } ?? [])
        return try jsonResult([
            "library_id": libraryID,
            "album": Self.albumDict(album)
        ])
    }

    private func handleRenameAlbum(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let albumID = optionalNonEmptyString(args["album_id"]),
              let name = optionalNonEmptyString(args["name"]) else {
            throw MCPToolError.invalidArgument("album_id and name are required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        guard await dataActor.album(for: albumID) != nil else {
            throw MCPToolError.notFound("Album not found: \(albumID)")
        }
        await dataActor.renameAlbum(withID: albumID, to: name)
        await onMutation([albumID])
        return try jsonResult([
            "library_id": libraryID,
            "album_id": albumID,
            "name": name
        ])
    }

    private func handleMoveAlbum(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let albumID = optionalNonEmptyString(args["album_id"]) else {
            throw MCPToolError.invalidArgument("album_id is required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        guard let existing = await dataActor.album(for: albumID) else {
            throw MCPToolError.notFound("Album not found: \(albumID)")
        }
        let newParentID = optionalNonEmptyString(args["parent_album_id"])
        if let newParentID {
            guard newParentID != albumID else {
                throw MCPToolError.invalidArgument("Cannot move an album into itself.")
            }
            guard await dataActor.album(for: newParentID) != nil else {
                throw MCPToolError.notFound("Destination parent album not found: \(newParentID)")
            }
            let descendants = await dataActor.descendantAlbums(ofAlbumWithID: albumID)
            if descendants.contains(where: { $0.id == newParentID }) {
                throw MCPToolError.invalidArgument("Cannot move an album into one of its descendants.")
            }
            await dataActor.addAlbum(withID: albumID, toAlbumWithID: newParentID)
        } else {
            await dataActor.removeParentAlbum(forAlbumWithidentifier: albumID)
        }
        var touched = [albumID]
        if let oldParent = existing.parentAlbumID { touched.append(oldParent) }
        if let newParentID { touched.append(newParentID) }
        await onMutation(touched)
        return try jsonResult([
            "library_id": libraryID,
            "album_id": albumID,
            "parent_album_id": newParentID as Any
        ])
    }

    private func handleMovePics(_ args: [String: Value]) async throws -> CallTool.Result {
        let picIDs = stringArray(args["pic_ids"])
        guard !picIDs.isEmpty else {
            throw MCPToolError.invalidArgument("pic_ids must be a non-empty array of strings.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let destinationAlbumID = optionalNonEmptyString(args["album_id"])
        if let destinationAlbumID {
            guard await dataActor.album(for: destinationAlbumID) != nil else {
                throw MCPToolError.notFound("Destination album not found: \(destinationAlbumID)")
            }
        }

        let existingPics = try await dataActor.pics(withIDs: picIDs)
        var touchedAlbums = Set(existingPics.compactMap(\.containingAlbumID))
        if let destinationAlbumID {
            await dataActor.addPics(withIDs: picIDs, toAlbumWithID: destinationAlbumID)
            touchedAlbums.insert(destinationAlbumID)
        } else {
            await dataActor.removeParentAlbum(forPicsWithIDs: picIDs)
        }
        await onMutation(Array(touchedAlbums))
        return try jsonResult([
            "library_id": libraryID,
            "moved_count": existingPics.count,
            "album_id": destinationAlbumID as Any
        ])
    }

    private func handleRenamePic(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let picID = optionalNonEmptyString(args["pic_id"]),
              let name = optionalNonEmptyString(args["name"]) else {
            throw MCPToolError.invalidArgument("pic_id and name are required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        guard await dataActor.pic(forID: picID) != nil else {
            throw MCPToolError.notFound("Pic not found: \(picID)")
        }
        await dataActor.renamePic(withID: picID, to: name)
        await onMutation([])
        return try jsonResult([
            "library_id": libraryID,
            "pic_id": picID,
            "name": name
        ])
    }

    private func handlePinPics(_ args: [String: Value]) async throws -> CallTool.Result {
        let picIDs = stringArray(args["pic_ids"])
        guard !picIDs.isEmpty, let pinned = args["pinned"]?.boolValue else {
            throw MCPToolError.invalidArgument("pic_ids and pinned are required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let existingIDs = try await dataActor.pics(withIDs: picIDs).map(\.id)
        await dataActor.setPinned(pinned, forPicsWithIDs: existingIDs)
        await onMutation([])
        return try jsonResult([
            "library_id": libraryID,
            "updated_count": existingIDs.count,
            "pinned": pinned
        ])
    }

    private func handleSetAlbumCover(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let picID = optionalNonEmptyString(args["pic_id"]) else {
            throw MCPToolError.invalidArgument("pic_id is required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        guard let pic = await dataActor.pic(forID: picID) else {
            throw MCPToolError.notFound("Pic not found: \(picID)")
        }
        guard let albumID = pic.containingAlbumID else {
            throw MCPToolError.invalidArgument("Pic is not inside an album.")
        }
        await dataActor.setAsAlbumCover(for: picID)
        await onMutation([albumID])
        return try jsonResult([
            "library_id": libraryID,
            "album_id": albumID,
            "pic_id": picID
        ])
    }

    private func handleTrashPics(_ args: [String: Value]) async throws -> CallTool.Result {
        let picIDs = stringArray(args["pic_ids"])
        guard !picIDs.isEmpty else {
            throw MCPToolError.invalidArgument("pic_ids must be a non-empty array of strings.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let existing = try await dataActor.pics(withIDs: picIDs)
        let touchedAlbums = Array(Set(existing.compactMap(\.containingAlbumID)))
        await dataActor.moveToRecentlyDeleted(picIDs: picIDs)
        await onMutation(touchedAlbums)
        return try jsonResult([
            "library_id": libraryID,
            "trashed_count": existing.count
        ])
    }

    private func handleRestorePics(_ args: [String: Value]) async throws -> CallTool.Result {
        let picIDs = stringArray(args["pic_ids"])
        guard !picIDs.isEmpty else {
            throw MCPToolError.invalidArgument("pic_ids must be a non-empty array of strings.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        let deletable = await dataActor.recentlyDeletedPicIDs(among: picIDs)
        await dataActor.restoreFromRecentlyDeleted(picIDs: deletable)
        await onMutation([])
        return try jsonResult([
            "library_id": libraryID,
            "restored_count": deletable.count
        ])
    }

    private func handleDeleteAlbum(_ args: [String: Value]) async throws -> CallTool.Result {
        guard let albumID = optionalNonEmptyString(args["album_id"]) else {
            throw MCPToolError.invalidArgument("album_id is required.")
        }
        let (libraryID, dataActor) = try await resolveDataActor(args)
        guard let album = await dataActor.album(for: albumID) else {
            throw MCPToolError.notFound("Album not found: \(albumID)")
        }
        let trashContents = args["trash_contents"]?.boolValue ?? false
        var trashedPicIDs: [String] = []
        if trashContents {
            trashedPicIDs = await dataActor.moveAlbumAndContentsToRecentlyDeleted(withID: albumID)
        } else {
            await dataActor.deleteAlbum(withID: albumID)
        }
        var touched = [albumID]
        if let parentID = album.parentAlbumID { touched.append(parentID) }
        await onMutation(touched)
        return try jsonResult([
            "library_id": libraryID,
            "deleted_album_id": albumID,
            "trash_contents": trashContents,
            "trashed_pic_count": trashedPicIDs.count
        ])
    }

    private struct SingleImportOutcome {
        let picID: String?
        let name: String
        let mediaType: String
        let skippedDuplicate: Bool
    }

    private struct DirectoryImportSummary {
        var importedCount = 0
        var skippedDuplicateCount = 0
        var skippedUnsupportedCount = 0
        var createdAlbumCount = 0
        var importedPicIDs: [String] = []
        var failures: [[String: String]] = []
        var touchedAlbumIDs: Set<String> = []
    }

    private func importSingleFile(
        at fileURL: URL,
        customName: String?,
        libraryID: String,
        albumID: String?,
        albumName: String?,
        skipDuplicates: Bool,
        dataActor: DataActor
    ) async throws -> SingleImportOutcome {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw MCPToolError.notFound("File not found: \(fileURL.path)")
        }
        let fileType = UTType(filenameExtension: fileURL.pathExtension)
        let baseName = customName ?? fileURL.deletingPathExtension().lastPathComponent

        if fileType?.conforms(to: .movie) == true {
            let fileSize = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard fileSize <= Self.maxVideoImportBytes else {
                throw MCPToolError.invalidArgument("Video exceeds maximum size of 2 GB: \(fileURL.lastPathComponent)")
            }
            if skipDuplicates, let poster = await Pic.makeVideoThumbnail(fileURL),
               await isDuplicateImage(poster, inLibrary: libraryID, albumID: albumID, albumName: albumName) {
                return SingleImportOutcome(picID: nil, name: baseName, mediaType: "video", skippedDuplicate: true)
            }
            let data = try Data(contentsOf: fileURL, options: .alwaysMapped)
            let duration = (try? await AVURLAsset(url: fileURL).load(.duration))?.seconds ?? 0
            let ext = fileURL.pathExtension.lowercased()
            guard let id = await dataActor.createVideo(
                baseName.isEmpty ? Pic.newVideoFilename() : baseName,
                data: data,
                duration: duration,
                fileExtension: ext.isEmpty ? "mov" : ext,
                inAlbumWithID: albumID
            ) else {
                throw MCPToolError.operationFailed("Failed to import video: \(fileURL.lastPathComponent)")
            }
            return SingleImportOutcome(picID: id, name: baseName, mediaType: "video", skippedDuplicate: false)
        }

        let data = try Data(contentsOf: fileURL)
        guard data.count <= Self.maxImportBytes else {
            throw MCPToolError.invalidArgument("File exceeds maximum size of 50 MB: \(fileURL.lastPathComponent)")
        }
        guard PlatformImage(data: data) != nil else {
            throw MCPToolError.invalidArgument("Unsupported media file: \(fileURL.lastPathComponent)")
        }

        if skipDuplicates, await isDuplicateImage(data, inLibrary: libraryID, albumID: albumID, albumName: albumName) {
            return SingleImportOutcome(picID: nil, name: baseName, mediaType: "pic", skippedDuplicate: true)
        }

        let name = baseName.isEmpty ? Pic.newFilename() : baseName
        guard let id = await dataActor.createPic(name, data: data, inAlbumWithID: albumID) else {
            throw MCPToolError.operationFailed("Failed to import image: \(fileURL.lastPathComponent)")
        }
        return SingleImportOutcome(picID: id, name: name, mediaType: "pic", skippedDuplicate: false)
    }

    private func importDirectory(
        at folderURL: URL,
        libraryID: String,
        destinationAlbumID: String?,
        destinationAlbumName: String?,
        recursive: Bool,
        createSubalbums: Bool,
        skipDuplicates: Bool,
        dataActor: DataActor
    ) async throws -> DirectoryImportSummary {
        var summary = DirectoryImportSummary()
        let contents = try FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        for entry in contents {
            let values = try? entry.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true {
                guard recursive else { continue }
                let nextAlbumID: String?
                let nextAlbumName: String?
                if createSubalbums {
                    let folderName = entry.lastPathComponent
                    if let existing = try await childAlbum(named: folderName, in: destinationAlbumID, dataActor: dataActor) {
                        nextAlbumID = existing.id
                        nextAlbumName = existing.name
                    } else {
                        let created = await dataActor.createAlbum(folderName, parentAlbumID: destinationAlbumID)
                        nextAlbumID = created.id
                        nextAlbumName = created.name
                        summary.createdAlbumCount += 1
                        summary.touchedAlbumIDs.insert(created.id)
                        if let destinationAlbumID { summary.touchedAlbumIDs.insert(destinationAlbumID) }
                    }
                } else {
                    nextAlbumID = destinationAlbumID
                    nextAlbumName = destinationAlbumName
                }
                let child = try await importDirectory(
                    at: entry,
                    libraryID: libraryID,
                    destinationAlbumID: nextAlbumID,
                    destinationAlbumName: nextAlbumName,
                    recursive: true,
                    createSubalbums: createSubalbums,
                    skipDuplicates: skipDuplicates,
                    dataActor: dataActor
                )
                summary.importedCount += child.importedCount
                summary.skippedDuplicateCount += child.skippedDuplicateCount
                summary.skippedUnsupportedCount += child.skippedUnsupportedCount
                summary.createdAlbumCount += child.createdAlbumCount
                summary.importedPicIDs.append(contentsOf: child.importedPicIDs)
                summary.failures.append(contentsOf: child.failures)
                summary.touchedAlbumIDs.formUnion(child.touchedAlbumIDs)
            } else {
                let utType = UTType(filenameExtension: entry.pathExtension)
                guard utType?.conforms(to: .image) == true || utType?.conforms(to: .movie) == true else {
                    summary.skippedUnsupportedCount += 1
                    continue
                }
                do {
                    let outcome = try await importSingleFile(
                        at: entry,
                        customName: nil,
                        libraryID: libraryID,
                        albumID: destinationAlbumID,
                        albumName: destinationAlbumName,
                        skipDuplicates: skipDuplicates,
                        dataActor: dataActor
                    )
                    if let picID = outcome.picID {
                        summary.importedCount += 1
                        summary.importedPicIDs.append(picID)
                        if let destinationAlbumID { summary.touchedAlbumIDs.insert(destinationAlbumID) }
                    } else if outcome.skippedDuplicate {
                        summary.skippedDuplicateCount += 1
                    }
                } catch {
                    summary.failures.append(["path": entry.path, "error": error.localizedDescription])
                }
            }
        }
        return summary
    }

    private func childAlbum(named name: String, in parentAlbumID: String?, dataActor: DataActor) async throws -> Album? {
        let parent: Album?
        if let parentAlbumID {
            guard let found = await dataActor.album(for: parentAlbumID) else { return nil }
            parent = found
        } else {
            parent = nil
        }
        let children = try await dataActor.albumsWithCounts(in: parent, sortedBy: .nameAscending)
        return children.first { $0.name == name }
    }

    private func validateAlbum(_ albumID: String?, in dataActor: DataActor) async throws -> String? {
        guard let albumID else { return nil }
        guard let album = await dataActor.album(for: albumID) else {
            throw MCPToolError.notFound("Album not found: \(albumID)")
        }
        return album.name
    }

    private func isDuplicateImage(
        _ data: Data,
        inLibrary libraryID: String,
        albumID: String?,
        albumName: String?
    ) async -> Bool {
        let libraryName = await LibrariesActor.shared.library(for: libraryID)?.name ?? ""
        let destination = SaveDestination.albums(
            libraryID: libraryID,
            libraryName: libraryName,
            albumID: albumID,
            albumName: albumName
        )
        let matches = await DuplicateChecker.matches(for: [.image(data)], in: destination)
        return !matches.isEmpty
    }

    private func decodeBase64Argument(_ value: Value?) -> Data? {
        guard let value else { return nil }
        switch value {
        case .data(_, let data):
            return data
        case .string(let raw):
            let cleaned: String
            if let commaIndex = raw.firstIndex(of: ","), raw.hasPrefix("data:") {
                cleaned = String(raw[raw.index(after: commaIndex)...])
            } else {
                cleaned = raw
            }
            return Data(base64Encoded: cleaned, options: [.ignoreUnknownCharacters])
        default:
            return nil
        }
    }

    private func optionalNonEmptyString(_ value: Value?) -> String? {
        guard let text = value?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return nil
        }
        return text
    }

    private func stringArray(_ value: Value?) -> [String] {
        value?.arrayValue?.compactMap(\.stringValue).filter { !$0.isEmpty } ?? []
    }

    private func parseAlbumSort(_ value: String?) -> SortType {
        switch value {
        case "name_desc": .nameDescending
        case "size_asc": .sizeAscending
        case "size_desc": .sizeDescending
        default: .nameAscending
        }
    }

    private static func albumDict(_ album: Album) -> [String: Any] {
        var dict: [String: Any] = [
            "id": album.id,
            "name": album.name,
            "has_custom_cover": album.hasCoverPhoto,
            "album_count": album.albumCount(),
            "pic_count": album.picCount(),
            "date_created": ISO8601DateFormatter().string(from: album.dateCreated)
        ]
        if let parentID = album.parentAlbumID {
            dict["parent_album_id"] = parentID
        }
        return dict
    }

    private static func picDict(_ pic: Pic) -> [String: Any] {
        var dict: [String: Any] = [
            "id": pic.id,
            "name": pic.name,
            "date_added": ISO8601DateFormatter().string(from: pic.dateAdded),
            "media_type": pic.isVideo ? "video" : "pic",
            "is_pinned": pic.isPinned
        ]
        if let albumID = pic.containingAlbumID {
            dict["album_id"] = albumID
        }
        if let duration = pic.duration {
            dict["duration"] = duration
        }
        if let ratio = pic.thumbnailAspectRatio {
            dict["aspect_ratio"] = ratio
        }
        if let dateDeleted = pic.dateDeleted {
            dict["date_deleted"] = ISO8601DateFormatter().string(from: dateDeleted)
        }
        return dict
    }

    private static func downscaledJPEG(_ data: Data, maxDimension: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82])
    }

    private func encodeJSONString(_ object: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private func jsonResult(_ object: Any) throws -> CallTool.Result {
        CallTool.Result(content: [.text(text: try encodeJSONString(object), annotations: nil, _meta: nil)])
    }

    private func errorResult(_ message: String) -> CallTool.Result {
        CallTool.Result(content: [.text(text: message, annotations: nil, _meta: nil)], isError: true)
    }
}

private enum MCPToolError: LocalizedError {
    case invalidArgument(String)
    case notFound(String)
    case operationFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidArgument(let message),
             .notFound(let message),
             .operationFailed(let message):
            message
        }
    }
}
