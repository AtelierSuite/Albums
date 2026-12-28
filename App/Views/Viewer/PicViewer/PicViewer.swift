import AppIntents
import AVKit
import Engine
import SwiftUI

struct PicViewer: ViewerLayout {

    @Environment(\.verticalSizeClass) var verticalSizeClass
    @Environment(\.dismiss) var dismiss
    @Environment(ViewerManager.self) var viewer
    @EnvironmentObject var navigation: NavigationManager
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(PictureInPictureManager.self) var pipManager
    #if os(macOS)
    @Environment(\.appearsActive) var appearsActive
    #endif

    @AppStorage(viewerFitToScreenKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")) var fitToScreen: Bool = false
    @AppStorage(viewerBackgroundTypeKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    var backgroundType: ViewerBackgroundType = .immersive
    @AppStorage(viewerShowResolutionKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    var showResolutionByDefault: Bool = true

    var pic: Pic

    @State var magnification: CGFloat = 1.0
    @State var containingAlbumName: String?
    @State var showImageSize: Bool = true
    @State var isRenamePicPresented: Bool = false
    @State var isConfirmingDeletePic: Bool = false
    @State var isInfoPresented: Bool = false
    @State var displayedAIContent: AIContentKind?
    @State var renamePicText: String = ""
    @State var displayedPicName: String = ""
    @State var isDisplayedPicPinned: Bool = false
    @State var videoResolution: CGSize?
    @State var photoContainerSize: CGSize = .zero
    @State var viewport: CGRect = .zero

    var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    var canShowInAlbum: Bool {
        guard viewer.allowsShowInAlbum, let displayedPic = viewer.displayedPic else { return false }
        return viewer.origin != .album(id: displayedPic.containingAlbumID)
    }

    var currentImage: PlatformImage? {
        viewer.displayedImage ?? viewer.displayedThumbnail
    }

    var shareImage: Image {
        Image(platformImage: currentImage ?? PlatformImage())
    }

    var body: some View {
        mainContent
        .frame(maxHeight: .infinity)
        .trackingViewport($viewport)
        .background {
            SwipeBackGestureDisabler()
                .frame(width: 0.0, height: 0.0)
        }
        .background {
            switch backgroundType {
            case .immersive:
                if let backgroundImage = currentImage {
                    ViewerImmersiveBackground(image: backgroundImage, orientationEdit: displayedOrientationEdit)
                }
            case .followSystem:
                Color(uiColor: .systemBackground)
                    .ignoresSafeArea()
            case .dark:
                Color.black
                    .ignoresSafeArea()
            }
        }
        .overlay(alignment: .top) {
            ToastOverlayView(priority: 1) {
                navigation.signalContentChanged()
            }
        }
        .navigationTitle(displayedPicName)
        .appEntityIdentifier(viewer.displayedPic.map { EntityIdentifier(for: PicEntity.self, identifier: $0.id) })
        #if os(macOS)
        .navigationSubtitle(containingAlbumName ?? "")
        #endif
        .navigationBarTitleDisplayMode(.inline)
        .alert("ViewTitle.Pics.Rename", isPresented: $isRenamePicPresented) {
            TextField(displayedPicName, text: $renamePicText)
                .textInputAutocapitalization(.words)
            Button("Shared.Rename") {
                let newName = renamePicText.trimmingCharacters(in: .whitespaces)
                guard !newName.isEmpty, let picID = viewer.displayedPic?.id else { return }
                Task {
                    await DataActor.shared.renamePic(withID: picID, to: newName)
                    viewer.displayedPic?.name = newName
                    if let index = viewer.allPics.firstIndex(where: { $0.id == picID }) {
                        viewer.allPics[index].name = newName
                    }
                    withAnimation(.smooth.speed(2.0)) {
                        displayedPicName = newName
                    }
                }
            }
            Button("Shared.Cancel", role: .cancel) { }
        }
        .toolbar {
            #if !os(macOS)
            ToolbarItem(placement: .principal) {
                VStack(spacing: 2.0) {
                    Button {
                        renamePicText = displayedPicName
                        isRenamePicPresented = true
                    } label: {
                        Text(displayedPicName)
                            .font(.headline)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    }
                    .buttonStyle(.plain)
                    if let containingAlbumName {
                        Text(containingAlbumName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            #endif
            if pipManager.isPossible, viewer.displayedPic?.isVideo != true {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Shared.PictureInPicture",
                           systemImage: pipManager.isActive ? "pip.exit" : "pip.enter") {
                        togglePictureInPicture()
                    }
                    .disabled(currentImage == nil || isEditingOrientation)
                }
            }
            if isLandscape {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    shareButton
                    if viewer.displayedPic?.isVideo != true {
                        rotateButton
                        flipButton
                    }
                    copyButton
                }
            } else {
                ToolbarItem(placement: .bottomBar) {
                    shareButton
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                if viewer.displayedPic?.isVideo != true {
                    ToolbarItemGroup(placement: .bottomBar) {
                        rotateButton
                        flipButton
                    }
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                }
                ToolbarItem(placement: .bottomBar) {
                    copyButton
                }
            }
            #if os(macOS)
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItemGroup(placement: .topBarTrailing) {
                moreActions
                deleteButton
                    .confirmationDialog("Shared.DeleteConfirmation.Pic", isPresented: $isConfirmingDeletePic,
                                        titleVisibility: .visible) {
                        deleteConfirmationActions
                    }
            }
            #else
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Shared.More", systemImage: "ellipsis") {
                    moreActions
                    Divider()
                    deleteButton
                }
                .confirmationDialog("Shared.DeleteConfirmation.Pic", isPresented: $isConfirmingDeletePic,
                                    titleVisibility: .visible) {
                    deleteConfirmationActions
                }
            }
            #endif
        }
        .toolbar(isLandscape ? .hidden : .automatic, for: .bottomBar)
        .modifier(PicInfoPresenter(isPresented: $isInfoPresented, aiContent: $displayedAIContent,
                                   pixelSize: displayedPixelSize, albumName: containingAlbumName))
        .onAppear {
            showImageSize = showResolutionByDefault
            #if DEBUG && ATELIER_SCREENSHOTS
            if ScreenshotSeeder.isActive && UserDefaults.standard.bool(forKey: "ScreenshotInfo") {
                isInfoPresented = true
            }
            #endif
        }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: .viewerCopyCommand)) { _ in
            guard appearsActive, viewer.displayedPic?.isVideo != true,
                  !isEditingOrientation, let image = currentImage else { return }
            UIPasteboard.general.image = image
            Haptics.notify(.success)
            CopiedToast.showCopied()
        }
        #endif
        .task(id: viewer.displayedPicID) {
            displayedPicName = viewer.displayedPic?.name ?? pic.name
            isDisplayedPicPinned = viewer.displayedPic?.isPinned ?? pic.isPinned
            displayedAIContent = viewer.displayedPic?.aiContent ?? pic.aiContent
            containingAlbumName = nil
            videoResolution = nil
            if let albumID = viewer.displayedPic?.containingAlbumID ?? pic.containingAlbumID {
                let name = await DataActor.shared.album(for: albumID)?.name
                withAnimation(.smooth.speed(2.0)) {
                    self.containingAlbumName = name
                }
            }
            if viewer.displayedPic?.isVideo == true, let videoURL = viewer.displayedVideoURL {
                let asset = AVURLAsset(url: videoURL)
                if let track = try? await asset.loadTracks(withMediaType: .video).first {
                    let size = try? await track.load(.naturalSize)
                    let transform = try? await track.load(.preferredTransform)
                    if let size, let transform {
                        let transformed = size.applying(transform)
                        videoResolution = CGSize(
                            width: abs(transformed.width),
                            height: abs(transformed.height)
                        )
                    } else if let size {
                        videoResolution = size
                    }
                }
            }
        }
    }
}
