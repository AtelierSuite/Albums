import Engine
import Foundation
import Photos
#if canImport(UIKit)
import UIKit
#endif
import SwiftUI

enum ViewPath: Hashable {
    case collection
    case albums
    case pics
    case picViewer(namespace: Namespace.ID)
    case album(album: Album)
    case settingsAttributions
    case settingsLabsFileExplorer
    case settingsLabsTestData
    case photosFolder(folder: PHObjectWrapper<PHCollectionList>)
    case photosAlbum(album: PHObjectWrapper<PHAssetCollection>)
    case photosAssetViewer(asset: PHObjectWrapper<PHAsset>, namespace: Namespace.ID)
    case picViewerRestore
    case library(id: String)
    case photosLibrary
    case recentlyDeleted

    var isLibraryRoot: Bool {
        switch self {
        case .library, .photosLibrary: true
        default: false
        }
    }
}
