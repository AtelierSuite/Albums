import Photos
import SwiftUI

struct PhotosAssetCarouselStrip: View {

    @Environment(PhotosViewerManager.self) var photosViewer

    var axis: Axis = .horizontal

    var body: some View {
        ViewerCarouselStrip(axis: axis, items: photosViewer.allAssets, itemID: \.localIdentifier,
                            currentIndex: photosViewer.currentIndex,
                            displayedID: photosViewer.displayedAssetID) { index in
            photosViewer.navigateTo(index: index)
        } thumbnail: { asset, isSelected in
            PhotosCarouselThumbnail(asset: asset, isSelected: isSelected)
        }
    }
}
