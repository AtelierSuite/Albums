import Engine
import Photos
import SwiftUI

extension PhotosFolderImportPickerView {

    func requestAuthorization() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
    }

    func fetchFolders() {
        items = PhotosManager.collections(in: folder)
        hasFetched = true
    }

    func albumCount(in folder: PHCollectionList) -> Int {
        var count = 0
        let result = PHCollection.fetchCollections(in: folder, options: nil)
        result.enumerateObjects { collection, _, _ in
            if collection is PHAssetCollection {
                count += 1
            }
        }
        return count
    }

    func totalImageCount(in folder: PHCollectionList) -> Int {
        var count = 0
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(
            format: "mediaType = %d OR mediaType = %d",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaType.video.rawValue
        )

        let result = PHCollection.fetchCollections(in: folder, options: nil)
        result.enumerateObjects { collection, _, _ in
            if let album = collection as? PHAssetCollection {
                count += PHAsset.fetchAssets(in: album, options: fetchOptions).count
            } else if let subfolder = collection as? PHCollectionList {
                count += totalImageCount(in: subfolder)
            }
        }
        return count
    }
}
