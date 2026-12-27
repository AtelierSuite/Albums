import Engine
import Foundation
import Photos

@MainActor
@Observable
class PhotosManager {

    #if DEBUG && ATELIER_SCREENSHOTS
    var authorizationStatus: PHAuthorizationStatus = .denied
    #else
    var authorizationStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    #endif

    func requestAuthorization() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        self.authorizationStatus = status
    }

    // MARK: - Fetch Top-Level Collections

    func fetchTopLevelCollections() -> [PHCollectionItem] {
        Self.collections(in: nil)
    }

    // MARK: - Fetch Collections in Folder

    func fetchCollections(in folder: PHCollectionList) -> [PHCollectionItem] {
        Self.collections(in: folder)
    }

    static func collections(in folder: PHCollectionList?) -> [PHCollectionItem] {
        let result = if let folder {
            PHCollection.fetchCollections(in: folder, options: nil)
        } else {
            PHCollectionList.fetchTopLevelUserCollections(with: nil)
        }
        var collected: [PHCollectionItem] = []
        result.enumerateObjects { collection, _, _ in
            if let album = collection as? PHAssetCollection {
                collected.append(.album(album))
            } else if let folder = collection as? PHCollectionList {
                collected.append(.folder(folder))
            }
        }
        return collected.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    // MARK: - Fetch Assets in Album

    func fetchAssets(in collection: PHAssetCollection, ascending: Bool = false) -> PHFetchResult<PHAsset> {
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(
            format: "mediaType = %d OR mediaType = %d",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaType.video.rawValue
        )
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: ascending)]
        return PHAsset.fetchAssets(in: collection, options: fetchOptions)
    }

    // MARK: - Fetch Assets Not in Any Album

    func fetchAssetsNotInAnyAlbum() async -> [PHAsset] {
        await Task.detached(priority: .userInitiated) {
            let allOptions = PHFetchOptions()
            allOptions.predicate = NSPredicate(
                format: "mediaType = %d OR mediaType = %d",
                PHAssetMediaType.image.rawValue,
                PHAssetMediaType.video.rawValue
            )
            allOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let allAssets = PHAsset.fetchAssets(with: allOptions)

            var albumedIdentifiers: Set<String> = []
            albumedIdentifiers.reserveCapacity(allAssets.count)
            let albums = PHAssetCollection.fetchAssetCollections(
                with: .album, subtype: .any, options: nil
            )
            albums.enumerateObjects { collection, _, _ in
                let fetchOptions = PHFetchOptions()
                fetchOptions.predicate = NSPredicate(
                    format: "mediaType = %d OR mediaType = %d",
                    PHAssetMediaType.image.rawValue,
                    PHAssetMediaType.video.rawValue
                )
                let assets = PHAsset.fetchAssets(in: collection, options: fetchOptions)
                assets.enumerateObjects { asset, _, _ in
                    albumedIdentifiers.insert(asset.localIdentifier)
                }
            }

            var result: [PHAsset] = []
            result.reserveCapacity(max(0, allAssets.count - albumedIdentifiers.count))
            allAssets.enumerateObjects { asset, _, _ in
                if !albumedIdentifiers.contains(asset.localIdentifier) {
                    result.append(asset)
                }
            }
            return result
        }.value
    }

    // MARK: - Nested Albums (Experimental)

    func resolveNestedAlbums(
        in folder: PHCollectionList
    ) -> ResolvedNestedAlbums {
        let folderName = folder.localizedTitle ?? ""
        let markerName = "▶︎ \(folderName)"
        var ownPicsCollection: PHAssetCollection?
        var albums: [PHAssetCollection] = []
        var folders: [PHCollectionList] = []

        let result = PHCollection.fetchCollections(in: folder, options: nil)
        result.enumerateObjects { collection, _, _ in
            if let album = collection as? PHAssetCollection {
                if album.localizedTitle == markerName {
                    ownPicsCollection = album
                } else {
                    albums.append(album)
                }
            } else if let subfolder = collection as? PHCollectionList {
                folders.append(subfolder)
            }
        }

        albums.sort {
            ($0.localizedTitle ?? "").localizedCaseInsensitiveCompare($1.localizedTitle ?? "") == .orderedAscending
        }
        folders.sort {
            ($0.localizedTitle ?? "").localizedCaseInsensitiveCompare($1.localizedTitle ?? "") == .orderedAscending
        }

        return ResolvedNestedAlbums(ownPicsCollection: ownPicsCollection, albums: albums, folders: folders)
    }

    // MARK: - Album Management

    nonisolated func createAlbum(named title: String) async throws -> PHAssetCollection {
        var placeholder: PHObjectPlaceholder?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            placeholder = request.placeholderForCreatedAssetCollection
        }
        guard let localIdentifier = placeholder?.localIdentifier,
              let collection = PHAssetCollection.fetchAssetCollections(
                  withLocalIdentifiers: [localIdentifier], options: nil
              ).firstObject else {
            throw PhotosManagerError.albumCreationFailed
        }
        return collection
    }

    nonisolated func renameAlbum(_ collection: PHAssetCollection, to newTitle: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let request = PHAssetCollectionChangeRequest(for: collection) else { return }
            request.title = newTitle
        }
    }

    nonisolated func deleteAlbum(_ collection: PHAssetCollection) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.deleteAssetCollections([collection] as NSFastEnumeration)
        }
    }

    nonisolated func moveAlbum(_ collection: PHAssetCollection, into folder: PHCollectionList) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let folderRequest = PHCollectionListChangeRequest(for: folder) else { return }
            folderRequest.addChildCollections([collection] as NSFastEnumeration)
        }
    }

    nonisolated func deleteFolder(_ folder: PHCollectionList) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHCollectionListChangeRequest.deleteCollectionLists([folder] as NSFastEnumeration)
        }
    }

    nonisolated func addAssets(_ assets: [PHAsset], to collection: PHAssetCollection) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let request = PHAssetCollectionChangeRequest(for: collection) else { return }
            request.addAssets(assets as NSFastEnumeration)
        }
    }

    func searchAlbums(matching searchText: String) -> [PHCollectionItem] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title CONTAINS[cd] %@", searchText)
        var results: [PHCollectionItem] = []
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: options)
        albums.enumerateObjects { collection, _, _ in
            results.append(.album(collection))
        }
        return results.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }
}

enum PhotosManagerError: LocalizedError {
    case albumCreationFailed

    var errorDescription: String? {
        switch self {
        case .albumCreationFailed: return String(localized: "Photos.Error.AlbumCreationFailed", table: "Photos")
        }
    }
}
