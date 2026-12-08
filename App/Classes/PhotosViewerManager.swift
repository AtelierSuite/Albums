import Engine
import Foundation
import Photos
import SwiftUI

@MainActor @Observable
class PhotosViewerManager {

    var displayedAsset: PHAsset?
    var allAssets: [PHAsset] = []
    var currentIndex: Int = 0

    var displayedThumbnail: PlatformImage?
    var displayedImage: PlatformImage?
    var downloadingAssetID: String?
    var downloadProgress: Double?
    var failedDownloadAssetID: String?

    var hasNext: Bool { currentIndex < allAssets.count - 1 }
    var hasPrevious: Bool { currentIndex > 0 }

    var displayedAssetID: String? { displayedAsset?.localIdentifier }

    var isDownloadingDisplayedAsset: Bool {
        downloadingAssetID != nil && downloadingAssetID == displayedAssetID
    }

    var didDisplayedAssetDownloadFail: Bool {
        failedDownloadAssetID != nil && failedDownloadAssetID == displayedAssetID
    }

    @ObservationIgnored var previewTargetSize = CGSize(width: 1024.0, height: 1024.0)
    @ObservationIgnored private var imageCache: [String: PlatformImage] = [:]
    @ObservationIgnored private var thumbnailCache: [String: PlatformImage] = [:]
    @ObservationIgnored private var requests: [String: PHImageRequestID] = [:]
    @ObservationIgnored private var thumbnailRequests: [String: PHImageRequestID] = [:]

    private let cacheWindow = 2

    func setDisplay(_ asset: PHAsset, in assets: [PHAsset]) {
        ViewerManager.incrementPicOpenCount()

        allAssets = assets
        currentIndex = assets.firstIndex(where: {
            $0.localIdentifier == asset.localIdentifier
        }) ?? 0
        show(asset)
    }

    func navigateTo(index: Int) {
        guard index >= 0, index < allAssets.count else { return }
        currentIndex = index
        show(allAssets[index])
    }

    func navigateToNext() {
        if hasNext {
            navigateTo(index: currentIndex + 1)
        }
    }

    func navigateToPrevious() {
        if hasPrevious {
            navigateTo(index: currentIndex - 1)
        }
    }

    func previewImage(at index: Int) -> PlatformImage? {
        guard index >= 0, index < allAssets.count else { return nil }
        let assetID = allAssets[index].localIdentifier
        return imageCache[assetID] ?? thumbnailCache[assetID]
    }

    func loadIfNeeded(_ asset: PHAsset) {
        if displayedAssetID != asset.localIdentifier {
            show(asset)
        } else if displayedImage == nil, asset.mediaType == .image {
            loadFullImage(for: asset)
        }
    }

    private func show(_ asset: PHAsset) {
        let assetID = asset.localIdentifier
        displayedAsset = asset
        displayedThumbnail = thumbnailCache[assetID]
        displayedImage = asset.mediaType == .image ? imageCache[assetID] : nil
        if displayedThumbnail == nil {
            loadThumbnail(for: asset)
        }
        if asset.mediaType == .image, displayedImage == nil {
            loadFullImage(for: asset)
        } else {
            prefetchAdjacentImages()
        }
        evictDistantCacheEntries()
    }

    private func loadThumbnail(for asset: PHAsset) {
        let assetID = asset.localIdentifier
        guard thumbnailRequests[assetID] == nil else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        thumbnailRequests[assetID] = PHCachingImageManager.default().requestImage(
            for: asset, targetSize: previewTargetSize, contentMode: .aspectFit, options: options
        ) { result, info in
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            let image = result
            Task { @MainActor in
                if !isDegraded {
                    self.thumbnailRequests.removeValue(forKey: assetID)
                }
                guard let image else { return }
                self.thumbnailCache[assetID] = image
                if self.displayedAssetID == assetID {
                    self.displayedThumbnail = image
                }
            }
        }
    }

    private func loadFullImage(for asset: PHAsset, isPrefetch: Bool = false) {
        let assetID = asset.localIdentifier
        guard requests[assetID] == nil, imageCache[assetID] == nil else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        if !isPrefetch {
            options.progressHandler = { progress, _, _, _ in
                Task { @MainActor in
                    guard self.displayedAssetID == assetID else { return }
                    if self.downloadingAssetID != assetID {
                        withAnimation(.smooth.speed(2.0)) {
                            self.downloadingAssetID = assetID
                            self.failedDownloadAssetID = nil
                        }
                    }
                    self.downloadProgress = progress
                }
            }
        }
        requests[assetID] = PHCachingImageManager.default().requestImage(
            for: asset, targetSize: PHImageManagerMaximumSize, contentMode: .default, options: options
        ) { result, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            let didFail = result == nil && !isCancelled
            let image = result
            Task { @MainActor in
                self.requests.removeValue(forKey: assetID)
                if self.downloadingAssetID == assetID || (didFail && self.displayedAssetID == assetID) {
                    withAnimation(.smooth.speed(2.0)) {
                        self.downloadingAssetID = nil
                        self.downloadProgress = nil
                        if didFail {
                            self.failedDownloadAssetID = assetID
                        }
                    }
                }
                guard let image else { return }
                self.imageCache[assetID] = image
                if self.displayedAssetID == assetID {
                    self.displayedImage = image
                    self.prefetchAdjacentImages()
                }
            }
        }
    }

    private func prefetchAdjacentImages() {
        for index in [currentIndex - 1, currentIndex + 1] where index >= 0 && index < allAssets.count {
            let asset = allAssets[index]
            if thumbnailCache[asset.localIdentifier] == nil {
                loadThumbnail(for: asset)
            }
            if asset.mediaType == .image {
                loadFullImage(for: asset, isPrefetch: true)
            }
        }
    }

    private func evictDistantCacheEntries() {
        guard !allAssets.isEmpty else { return }
        let keepRange = max(0, currentIndex - cacheWindow)...min(allAssets.count - 1, currentIndex + cacheWindow)
        let keepIDs = Set(allAssets[keepRange].map(\.localIdentifier))
        imageCache = imageCache.filter { keepIDs.contains($0.key) }
        thumbnailCache = thumbnailCache.filter { keepIDs.contains($0.key) }
        for (assetID, requestID) in requests where !keepIDs.contains(assetID) {
            PHCachingImageManager.default().cancelImageRequest(requestID)
            requests.removeValue(forKey: assetID)
        }
    }
}
