import Engine
import AVKit
import Photos
import SwiftUI

extension PhotosAssetViewer {

    @ViewBuilder
    var shareButton: some View {
        if currentAsset.mediaType == .video {
            if let videoExportURL {
                ShareLink(
                    "Shared.Share",
                    item: videoExportURL,
                    preview: SharePreview(displayName)
                )
            } else {
                Button("Shared.Share", systemImage: "square.and.arrow.up") { }
                    .disabled(true)
            }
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

    @ViewBuilder
    var mainContent: some View {
        if isLandscape {
            HStack(spacing: 0.0) {
                if photosViewer.allAssets.count > 1 {
                    PhotosAssetCarouselStripVertical()
                        .padding(.vertical, fitToScreen ? 0.0 : -8.0)
                        .hiddenWhileZoomed(magnification > 1.0, toward: .leading)
                }
                imageContent
                    .zIndex(1)
            }
            .padding(fitToScreen ? 0.0 : 8.0)
            .padding(.leading, fitToScreen ? 0.0 : 40.0)
        } else {
            VStack(alignment: .center, spacing: 0.0) {
                imageContent
                    .zIndex(1)

                if photosViewer.allAssets.count > 1 {
                    PhotosAssetCarouselStrip()
                        .padding(.top, fitToScreen ? 12.0 : 0.0)
                        .padding(.horizontal, fitToScreen ? 0.0 : -20.0)
                        .hiddenWhileZoomed(magnification > 1.0, toward: .bottom)
                }
            }
            .padding([.top, .horizontal], fitToScreen ? 0.0 : 20.0)
            #if os(macOS)
            .padding(.bottom, 16.0)
            #endif
        }
    }

    var imageCornerRadius: CGFloat {
        fitToScreen ? 0.0 : 8.0
    }

    var imageShadowOpacity: CGFloat {
        fitToScreen ? 0.0 : 0.2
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
            .padding(.top, fitToScreen ? 0.0 : (isLandscape ? 4.0 : 20.0))
            .padding(.bottom, fitToScreen || isLandscape ? 0.0 : 20.0)
            .shadow(color: .black.opacity(imageShadowOpacity), radius: 4.0, x: 0.0, y: 4.0)
    }

    var swipeHitInsets: EdgeInsets {
        guard !fitToScreen else { return EdgeInsets() }
        if isLandscape {
            return EdgeInsets(top: 8.0, leading: 0.0, bottom: 8.0, trailing: 8.0)
        }
        return EdgeInsets(top: 20.0, leading: 20.0, bottom: 0.0, trailing: 20.0)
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
        .padding(.top, fitToScreen ? 0.0 : (isLandscape ? 4.0 : 20.0))
        .padding(.bottom, fitToScreen || isLandscape ? 0.0 : 20.0)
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
                HStack(alignment: .center, spacing: 2.0) {
                    Text(verbatim: "\(Int(displayedImage.size.width * displayedImage.scale))")
                    Text(verbatim: "×")
                    Text(verbatim: "\(Int(displayedImage.size.height * displayedImage.scale))")
                }
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.bar, in: .capsule)
                .padding(8)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            photoContainerSize = newSize
        }
        .padding(.top, fitToScreen ? 0.0 : (isLandscape ? 4.0 : 20.0))
        .padding(.bottom, fitToScreen || isLandscape ? 0.0 : 20.0)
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
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic

        PHImageManager.default().requestPlayerItem(
            forVideo: currentAsset, options: options
        ) { playerItem, _ in
            if let playerItem {
                DispatchQueue.main.async {
                    self.videoPlayer = AVPlayer(playerItem: playerItem)
                }
            }
        }
    }

    func exportVideoForSharing() async {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat

        let exportSession: AVAssetExportSession? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestExportSession(
                forVideo: currentAsset,
                options: options,
                exportPreset: AVAssetExportPresetPassthrough
            ) { session, _ in
                nonisolated(unsafe) let result = session
                continuation.resume(returning: result)
            }
        }

        guard let exportSession else { return }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")

        guard (try? await exportSession.export(to: tempURL, as: .mov)) != nil else { return }
        self.videoExportURL = tempURL
    }
}
