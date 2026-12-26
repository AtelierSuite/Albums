import AVKit
import Engine
import SwiftUI

extension PicViewer {

    @ViewBuilder
    var mainContent: some View {
        if isLandscape {
            HStack(spacing: 0.0) {
                if viewer.allPics.count > 1 {
                    PicCarouselStrip(axis: .vertical)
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

                if viewer.allPics.count > 1 {
                    PicCarouselStrip()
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
        ViewerSwipePager(currentIndex: viewer.currentIndex, hasPrevious: viewer.hasPrevious,
                         hasNext: viewer.hasNext, isEnabled: magnification == 1.0,
                         hitInsets: swipeHitInsets) { index in
            viewer.navigateTo(index: index)
        } neighbor: { index in
            if let image = viewer.previewImage(at: index) {
                neighborPreview(image, at: index)
            }
        } current: {
            currentContent
        }
    }

    @ViewBuilder
    var currentContent: some View {
        if viewer.displayedPic?.isVideo == true {
            videoContent
        } else {
            photoContent
        }
    }

    func neighborPreview(_ image: PlatformImage, at index: Int) -> some View {
        Image(platformImage: image)
            .resizable()
            .scaledToFit()
            .clipShape(.rect(cornerRadius: imageCornerRadius))
            .orientationEdit(viewer.orientationEdit(for: viewer.allPics[index].id), imageSize: image.size,
                             in: photoContainerSize)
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
        ViewerDownloadStatusBadge(isDownloading: viewer.isDownloadingDisplayedOriginal,
                                  progress: viewer.downloadProgress,
                                  didFail: viewer.didDisplayedOriginalDownloadFail)
    }

    var downloadStatusAlignment: Alignment {
        viewer.displayedImage == nil && viewer.displayedThumbnail == nil && viewer.videoPlayer == nil
            ? .center : .bottomTrailing
    }

    var videoAspectRatio: CGFloat? {
        guard let thumbnail = viewer.displayedThumbnail,
              thumbnail.size.height > 0 else { return nil }
        return thumbnail.size.width / thumbnail.size.height
    }

    var videoContent: some View {
        VStack(spacing: 8.0) {
            Group {
                if let player = viewer.videoPlayer {
                    VideoPlayerView(player: player)
                        .aspectRatio(videoAspectRatio ?? 16.0 / 9.0, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: imageCornerRadius))
                } else if let thumbnail = viewer.displayedThumbnail {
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
            .overlay(alignment: .topLeading) {
                aiContentOverlay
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

    var displayedImageSize: CGSize {
        viewer.displayedImage?.size ?? viewer.displayedThumbnail?.size ?? .zero
    }

    var photoContent: some View {
        ZStack {
            if let thumbnail = viewer.displayedThumbnail {
                Image(platformImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: imageCornerRadius))
                    .opacity(viewer.displayedImage == nil ? 1 : 0)
            }
            if let fullImage = viewer.displayedImage {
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
        .overlay(alignment: .topLeading) {
            if displayedOrientationEdit.isIdentity {
                aiContentOverlay
            }
        }
        .overlay(alignment: .bottomLeading) {
            if showImageSize, magnification == 1.0, displayedOrientationEdit.isIdentity,
               let displayedImage = viewer.displayedImage {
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
        .orientationEdit(displayedOrientationEdit, imageSize: displayedImageSize, in: photoContainerSize)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            photoContainerSize = newSize
        }
        .padding(.top, fitToScreen ? 0.0 : (isLandscape ? 4.0 : 20.0))
        .padding(.bottom, fitToScreen || isLandscape ? 0.0 : 20.0)
        .shadow(color: .black.opacity(imageShadowOpacity), radius: 4.0, x: 0.0, y: 4.0)
        .zoomable(scale: $magnification, contentSize: fittedPhotoSize, viewport: viewport,
                  resetID: [AnyHashable(viewer.displayedPicID), AnyHashable(displayedOrientationEdit)]) {
            withAnimation(.smooth.speed(2)) {
                showImageSize.toggle()
            }
        }
        .zIndex(1)
    }

    var fittedPhotoSize: CGSize {
        let edit = displayedOrientationEdit.normalized
        let imageSize = displayedImageSize
        let displayedSize = edit.swapsDimensions
            ? CGSize(width: imageSize.height, height: imageSize.width) : imageSize
        return aspectFitSize(displayedSize, in: photoContainerSize)
    }

    func deleteDisplayedPic() {
        guard let pic = viewer.displayedPic else { return }
        viewer.discardOrientationEdits(forPicIDs: [pic.id])
        Task {
            await DataActor.shared.moveToRecentlyDeleted(picIDs: [pic.id])
            navigation.signalContentChanged()
            if let albumID = pic.containingAlbumID {
                AlbumCoverCache.shared.removeImages(forAlbumID: albumID)
            }
            if !viewer.removeDisplayedPicAndShowNeighbor() {
                dismiss()
            }
        }
    }

    func toggleDisplayedPicPin() {
        guard let pic = viewer.displayedPic else { return }
        let isPinning = !pic.isPinned
        Task {
            await DataActor.shared.setPinned(isPinning, forPicsWithIDs: [pic.id])
            pic.pinnedAt = isPinning ? .now : nil
            isDisplayedPicPinned = isPinning
            navigation.signalContentChanged()
        }
    }

    func togglePictureInPicture() {
        guard !pipManager.isActive else {
            pipManager.stop()
            return
        }
        guard let image = currentImage else { return }

        let picToRestore = viewer.displayedPic
        let picsToRestore = viewer.allPics

        #if os(macOS)
        pipManager.start(with: image) {
            if let pic = picToRestore {
                ViewerWindowController.open(.pic(selectedID: pic.id, siblingIDs: picsToRestore.map(\.id)))
            }
        }
        #else
        let indexToRestore = viewer.currentIndex
        pipManager.start(with: image) { [viewer] in
            if let pic = picToRestore {
                viewer.allPics = picsToRestore
                viewer.currentIndex = indexToRestore
                viewer.setDisplay(pic) {}
            }
        }
        #endif
    }

    func showInAlbum() {
        guard let pic = viewer.displayedPic else { return }
        let albumID = pic.containingAlbumID
        let libraryID = libraryManager.currentLibrary.id
        #if os(macOS)
        (NSApp.delegate as? AppDelegate)?.showMainWindow()
        #else
        viewer.origin = .album(id: albumID)
        #endif
        Task {
            await navigation.showInAlbum(picID: pic.id, albumID: albumID, libraryID: libraryID)
        }
    }
}
