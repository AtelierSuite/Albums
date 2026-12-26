import Engine
import AVKit
import Photos
import SwiftUI

extension PhotosAssetViewer {

    @ViewBuilder
    var shareButton: some View {
        if currentAsset.mediaType == .video {
            ShareLink(
                "Shared.Share",
                item: PHAssetVideoShareable(localIdentifier: currentAsset.localIdentifier),
                preview: SharePreview(displayName)
            )
        } else {
            ShareLink(
                "Shared.Share",
                item: shareImage,
                preview: SharePreview(
                    displayName,
                    image: shareImage
                )
            )
            .disabled(currentImage == nil)
        }
    }

    @ViewBuilder
    var copyButton: some View {
        if currentAsset.mediaType != .video {
            Button("Shared.Copy", systemImage: "doc.on.doc") {
                if let image = currentImage {
                    UIPasteboard.general.image = image
                    Haptics.notify(.success)
                    CopiedToast.showCopied()
                }
            }
            .disabled(currentImage == nil)
        }
    }

    var mainContent: some View {
        viewerLayout(showsCarousel: photosViewer.allAssets.count > 1, content: imageContent) { axis in
            PhotosAssetCarouselStrip(axis: axis)
        }
    }

    var imageContent: some View {
        ViewerSwipePager(currentIndex: photosViewer.currentIndex, hasPrevious: photosViewer.hasPrevious,
                         hasNext: photosViewer.hasNext, isEnabled: magnification == 1.0,
                         hitInsets: swipeHitInsets) { index in
            photosViewer.navigateTo(index: index)
        } neighbor: { index in
            if let image = photosViewer.previewImage(at: index) {
                neighborPreview(image)
            }
        } current: {
            currentContent
        }
    }

    @ViewBuilder
    var currentContent: some View {
        if currentAsset.mediaType == .video {
            videoContent
        } else {
            photoContent
        }
    }

    func neighborPreview(_ image: PlatformImage) -> some View {
        Image(platformImage: image)
            .resizable()
            .scaledToFit()
            .clipShape(.rect(cornerRadius: imageCornerRadius))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(imageInsets)
            .shadow(color: .black.opacity(imageShadowOpacity), radius: 4.0, x: 0.0, y: 4.0)
    }

    var downloadStatusOverlay: some View {
        ViewerDownloadStatusBadge(isDownloading: photosViewer.isDownloadingDisplayedAsset,
                                  progress: photosViewer.downloadProgress,
                                  didFail: photosViewer.didDisplayedAssetDownloadFail)
    }

    var downloadStatusAlignment: Alignment {
        currentImage == nil && videoPlayer == nil ? .center : .bottomTrailing
    }

    var videoAspectRatio: CGFloat {
        guard currentAsset.pixelHeight > 0 else { return 16.0 / 9.0 }
        return CGFloat(currentAsset.pixelWidth) / CGFloat(currentAsset.pixelHeight)
    }

    var videoContent: some View {
        VStack(spacing: 8.0) {
            Group {
                if let videoPlayer {
                    VideoPlayerView(player: videoPlayer)
                        .aspectRatio(videoAspectRatio, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: imageCornerRadius))
                } else if let thumbnail = photosViewer.displayedThumbnail {
                    Image(platformImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: imageCornerRadius))
                }
            }
            .shadow(color: .black.opacity(imageShadowOpacity), radius: 4.0, x: 0.0, y: 4.0)
            .overlay(alignment: downloadStatusAlignment) {
                downloadStatusOverlay
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(imageInsets)
        .zIndex(1)
        .onTapGesture {
            withAnimation(.smooth.speed(2)) {
                showImageSize.toggle()
            }
        }
    }

    var photoContent: some View {
        ZStack {
            if let thumbnail = photosViewer.displayedThumbnail {
                Image(platformImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: imageCornerRadius))
                    .opacity(photosViewer.displayedImage == nil ? 1 : 0)
            }
            if let fullImage = photosViewer.displayedImage {
                Image(platformImage: fullImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: imageCornerRadius))
            }
        }
        .transaction { $0.animation = nil }
        .overlay(alignment: downloadStatusAlignment) {
            downloadStatusOverlay
        }
        .overlay(alignment: .bottomLeading) {
            if showImageSize, magnification == 1.0, let displayedImage = photosViewer.displayedImage {
                ViewerResolutionBadge(image: displayedImage)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            photoContainerSize = newSize
        }
        .padding(imageInsets)
        .shadow(color: .black.opacity(imageShadowOpacity), radius: 4.0, x: 0.0, y: 4.0)
        .zoomable(scale: $magnification,
                  contentSize: aspectFitSize(currentImage?.size ?? .zero, in: photoContainerSize),
                  viewport: viewport,
                  resetID: currentAsset.localIdentifier) {
            withAnimation(.smooth.speed(2)) {
                showImageSize.toggle()
            }
        }
        .zIndex(1)
    }

    func togglePictureInPicture() {
        guard !pipManager.isActive else {
            pipManager.stop()
            return
        }
        guard let image = currentImage else { return }

        let assetToRestore = photosViewer.displayedAsset
        let assetsToRestore = photosViewer.allAssets

        #if os(macOS)
        pipManager.start(with: image) {
            if let asset = assetToRestore {
                ViewerWindowController.open(.photo(selectedID: asset.localIdentifier,
                                                   siblingIDs: assetsToRestore.map(\.localIdentifier)))
            }
        }
        #else
        let indexToRestore = photosViewer.currentIndex
        pipManager.start(with: image) { [photosViewer] in
            if assetToRestore != nil {
                photosViewer.allAssets = assetsToRestore
                photosViewer.navigateTo(index: indexToRestore)
            }
        }
        #endif
    }

    func loadVideoPlayer() {
        let assetID = currentAsset.localIdentifier
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic

        if photosViewer.failedDownloadAssetID == assetID {
            photosViewer.failedDownloadAssetID = nil
        }
        PHImageManager.default().requestPlayerItem(
            forVideo: currentAsset, options: options
        ) { playerItem, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            DispatchQueue.main.async {
                guard currentAsset.localIdentifier == assetID else { return }
                if let playerItem {
                    self.videoPlayer = AVPlayer(playerItem: playerItem)
                } else if !isCancelled {
                    withAnimation(.smooth.speed(2.0)) {
                        photosViewer.failedDownloadAssetID = assetID
                    }
                }
            }
        }
    }
}
