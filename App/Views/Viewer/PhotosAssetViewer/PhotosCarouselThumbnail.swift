import Engine
import Photos
import SwiftUI

struct PhotosCarouselThumbnail: View {

    let asset: PHAsset
    let isSelected: Bool

    @Environment(\.displayScale) private var displayScale

    @State private var thumbnail: PlatformImage?
    @State private var requestID: PHImageRequestID?

    var body: some View {
        ViewerCarouselThumbnailFrame(image: thumbnail, isSelected: isSelected)
            .task(id: asset.localIdentifier) {
                loadThumbnail()
            }
            .onDisappear {
                if let requestID {
                    PHCachingImageManager.default().cancelImageRequest(requestID)
                    self.requestID = nil
                }
                thumbnail = nil
            }
    }

    private func loadThumbnail() {
        let manager = PHCachingImageManager.default()
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        let targetSize = CGSize(width: 48.0 * displayScale,
                                height: 48.0 * displayScale)

        requestID = manager.requestImage(for: asset, targetSize: targetSize,
                             contentMode: .aspectFill, options: options) { result, _ in
            if let result {
                DispatchQueue.main.async {
                    self.thumbnail = result
                }
            }
        }
    }
}
