import Engine
import AVKit
import Photos
import SwiftUI

struct PhotosAssetViewer: View {

    @Environment(\.verticalSizeClass) var verticalSizeClass
    @Environment(PhotosViewerManager.self) var photosViewer
    @EnvironmentObject var navigation: NavigationManager
    @Environment(PictureInPictureManager.self) var pipManager

    @AppStorage(viewerFitToScreenKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")) var fitToScreen: Bool = false
    @AppStorage(viewerBackgroundTypeKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    var backgroundType: ViewerBackgroundType = .immersive
    @AppStorage(viewerShowResolutionKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    var showResolutionByDefault: Bool = true

    let asset: PHAsset

    @Environment(\.displayScale) var displayScale
    #if os(macOS)
    @Environment(\.appearsActive) var appearsActive
    #endif

    @State var showImageSize: Bool = true
    @State var magnification: CGFloat = 1.0
    @State var photoContainerSize: CGSize = .zero
    @State var viewport: CGRect = .zero
    @State var videoPlayer: AVPlayer?
    @State var videoExportURL: URL?

    var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    var currentAsset: PHAsset {
        photosViewer.displayedAsset ?? asset
    }

    var currentImage: PlatformImage? {
        photosViewer.displayedImage ?? photosViewer.displayedThumbnail
    }

    var shareImage: Image {
        if let image = currentImage, let cgImage = image.cgImage {
            Image(cgImage, scale: image.scale, label: Text(""))
        } else {
            Image(platformImage: PlatformImage())
        }
    }

    var displayName: String {
        if let resource = PHAssetResource.assetResources(for: currentAsset).first {
            return resource.originalFilename
        }
        return currentAsset.localIdentifier
    }

    var body: some View {
        mainContent
        .frame(maxHeight: .infinity)
        .trackingViewport($viewport)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            guard newSize.width > 0.0, newSize.height > 0.0 else { return }
            photosViewer.previewTargetSize = CGSize(width: newSize.width * displayScale,
                                                    height: newSize.height * displayScale)
        }
        .background {
            SwipeBackGestureDisabler()
                .frame(width: 0.0, height: 0.0)
        }
        .background {
            switch backgroundType {
            case .immersive:
                if let backgroundImage = currentImage {
                    ViewerImmersiveBackground(image: backgroundImage)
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
                navigation.signalDataChanged()
            }
        }
        .navigationTitle(displayName)
        #if os(macOS)
        .navigationSubtitle(currentAsset.creationDate?.formatted(date: .abbreviated, time: .omitted) ?? "")
        #endif
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            #if !os(macOS)
            if let creationDate = currentAsset.creationDate {
                ToolbarItem(placement: .subtitle) {
                    Text(creationDate, style: .date)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            #endif
            if pipManager.isPossible, currentAsset.mediaType != .video {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Shared.PictureInPicture",
                           systemImage: pipManager.isActive ? "pip.exit" : "pip.enter") {
                        togglePictureInPicture()
                    }
                    .disabled(currentImage == nil)
                }
            }
            if isLandscape {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    shareButton
                    copyButton
                }
            } else {
                ToolbarItem(placement: .bottomBar) {
                    shareButton
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    copyButton
                }
            }
            #if !os(macOS)
            if currentAsset.mediaType == .video {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Shared.More", systemImage: "ellipsis") {
                        ViewerVideoLoopToggle()
                    }
                }
            }
            #endif
        }
        .toolbar(isLandscape ? .hidden : .automatic, for: .bottomBar)
        .onAppear {
            showImageSize = showResolutionByDefault
        }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: .viewerCopyCommand)) { _ in
            guard appearsActive, currentAsset.mediaType != .video, let image = currentImage else { return }
            UIPasteboard.general.image = image
            Haptics.notify(.success)
            CopiedToast.showCopied()
        }
        #endif
        .task(id: currentAsset.localIdentifier) {
            photosViewer.loadIfNeeded(currentAsset)
            videoPlayer?.pause()
            videoPlayer = nil
            videoExportURL = nil
            if currentAsset.mediaType == .video {
                loadVideoPlayer()
                await exportVideoForSharing()
            }
        }
    }
}
