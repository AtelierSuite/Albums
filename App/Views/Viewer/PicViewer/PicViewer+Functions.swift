import AVKit
import Engine
import SwiftUI

extension PicViewer {

    @ViewBuilder
    var mainContent: some View {
        if isLandscape {
            HStack(spacing: 0.0) {
                if viewer.allPics.count > 1 {
                    PicCarouselStripVertical()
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

    @ViewBuilder
    var imageContent: some View {
        ZStack {
            if swipeOffset > 0.0,
               let previousImage = viewer.previewImage(at: viewer.currentIndex - 1) {
                neighborPreview(previousImage, at: viewer.currentIndex - 1)
                    .offset(x: swipeOffset - swipeSlideDistance)
            }
            if swipeOffset < 0.0,
               let nextImage = viewer.previewImage(at: viewer.currentIndex + 1) {
                neighborPreview(nextImage, at: viewer.currentIndex + 1)
                    .offset(x: swipeOffset + swipeSlideDistance)
            }
            currentContent
                .offset(x: swipeOffset)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            swipeContentWidth = newWidth
        }
        .contentShape(SwipeHitShape(insets: swipeHitInsets))
        .gesture(HorizontalSwipeGesture(isEnabled: magnification == 1.0, onChanged: trackSwipe) { translation, predicted, velocity in
            endSwipeTracking(translation: translation, predictedTranslation: predicted, velocity: velocity)
        })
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

    var swipeSlideDistance: CGFloat {
        max(swipeContentWidth, 1.0) + 32.0
    }

    func trackSwipe(translation: CGFloat) {
        guard magnification == 1.0 else { return }
        if !isSwipeTracking {
            finalizePendingSwipe()
            swipeBase = swipeOffset
            isSwipeTracking = true
        }
        var offset = swipeBase + translation
        if swipeBase == 0.0,
           (!viewer.hasPrevious && offset > 0.0) || (!viewer.hasNext && offset < 0.0) {
            offset /= 3.0
        }
        swipeOffset = offset
    }

    func endSwipeTracking(translation: CGFloat, predictedTranslation: CGFloat, velocity: CGFloat) {
        guard isSwipeTracking else { return }
        isSwipeTracking = false
        endSwipe(predictedOffset: swipeOffset + (predictedTranslation - translation), velocity: velocity)
    }

    func endSwipe(predictedOffset: CGFloat, velocity: CGFloat) {
        let threshold = swipeSlideDistance / 3.0
        if predictedOffset < -threshold, viewer.hasNext {
            commitSwipe(destination: -swipeSlideDistance, target: viewer.currentIndex + 1, velocity: velocity)
        } else if predictedOffset > threshold, viewer.hasPrevious {
            commitSwipe(destination: swipeSlideDistance, target: viewer.currentIndex - 1, velocity: velocity)
        } else {
            animateSwipe(to: 0.0, velocity: velocity)
        }
    }

    func commitSwipe(destination: CGFloat, target: Int, velocity: CGFloat) {
        // Slide to the off-screen target immediately so the spring starts the moment the finger
        // lifts. The index swap is deferred to finalizePendingSwipe, which runs either when this
        // animation completes or as soon as the next drag begins, so rapid swipes never act on a
        // stale index.
        pendingSwipeTarget = target
        animateSwipe(to: destination, velocity: velocity) {
            finalizePendingSwipe()
        }
    }

    func finalizePendingSwipe() {
        guard let target = pendingSwipeTarget else { return }
        pendingSwipeTarget = nil
        let advancing = target > viewer.currentIndex
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            viewer.navigateTo(index: target)
            swipeOffset += advancing ? swipeSlideDistance : -swipeSlideDistance
        }
    }

    func animateSwipe(to destination: CGFloat, velocity: CGFloat, completion: (() -> Void)? = nil) {
        let distance = destination - swipeOffset
        // interpolatingSpring expects initialVelocity normalized as a fraction of the
        // remaining distance per second, so the gesture velocity carries into the animation
        let initialVelocity = abs(distance) > 0.1 ? velocity / distance : 0.0
        withAnimation(.interpolatingSpring(stiffness: 280.0, damping: 30.0,
                                           initialVelocity: initialVelocity)) {
            swipeOffset = destination
        } completion: {
            completion?()
        }
    }

    /// Bottom-trailing indicator shared by photo and video content: a progress ring or spinner while
    /// the original is downloading from iCloud, or a tappable error badge if the download failed.
    @ViewBuilder
    var downloadStatusOverlay: some View {
        if viewer.didDisplayedOriginalDownloadFail {
            Button {
                showDownloadFailedPopover = true
            } label: {
                Image(systemName: "exclamationmark.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .orange)
                    .frame(width: 20.0, height: 20.0)
                    .shadow(color: .black.opacity(0.4), radius: 2.0)
                    .padding(8.0)
            }
            .buttonStyle(.plain)
            .transition(.opacity)
            .popover(isPresented: $showDownloadFailedPopover) {
                VStack(alignment: .leading, spacing: 8.0) {
                    Label("Shared.OriginalUnavailable.Title", systemImage: "exclamationmark.circle")
                        .font(.headline)
                    Text("Shared.OriginalUnavailable.Description")
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 260.0, alignment: .leading)
                .padding()
                .presentationCompactAdaptation(.popover)
            }
        } else if viewer.isDownloadingDisplayedOriginal {
            Group {
                if let progress = viewer.downloadProgress {
                    ZStack {
                        Circle()
                            .stroke(.white.opacity(0.35), lineWidth: 2.5)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .animation(.smooth, value: progress)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
            }
            .frame(width: 20.0, height: 20.0)
            .shadow(color: .black.opacity(0.4), radius: 2.0)
            .padding(8.0)
            .transition(.opacity)
        }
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
            navigation.signalDataChanged()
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

private struct SwipeHitShape: Shape {

    var insets: EdgeInsets

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - insets.leading,
                    y: rect.minY - insets.top,
                    width: rect.width + insets.leading + insets.trailing,
                    height: rect.height + insets.top + insets.bottom))
    }
}
