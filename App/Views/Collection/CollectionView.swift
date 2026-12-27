import Engine
import Photos
import SwiftUI

struct CollectionView: View {

    @EnvironmentObject var navigation: NavigationManager
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(ViewerManager.self) var viewer
    @State var hasRestoredPath: Bool = false

    @AppStorage("PhotosModeEnabled",
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")) var isPhotosModeEnabled: Bool = false

    private var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }

    var body: some View {
        if isPhone {
            Group {
                if hasRestoredPath {
                    navigationStack
                } else {
                    Color(uiColor: .systemBackground)
                        .ignoresSafeArea()
                }
            }
            .task(id: libraryManager.hasLoadedLibraries) {
                guard libraryManager.hasLoadedLibraries, !hasRestoredPath else { return }
                #if DEBUG
                if ScreenshotSeeder.isActive {
                    if navigation.collectionTabPath.isEmpty {
                        navigation.collectionTabPath = [.library(id: PicLibrary.defaultID)]
                    }
                    hasRestoredPath = true
                    return
                }
                #endif
                navigation.collectionTabPath = await navigation.restoredLibraryPath(
                    currentLibraryID: libraryManager.currentLibrary.id,
                    isPhotosModeEnabled: isPhotosModeEnabled
                )
                hasRestoredPath = true
            }
            .onChange(of: navigation.collectionTabPath) { _, _ in
                guard hasRestoredPath else { return }
                navigation.saveLibraryLocation()
            }
            .onChange(of: libraryManager.currentLibrary.id) { _, newID in
                guard case .library(let openID) = navigation.collectionTabPath.first,
                      openID != newID else { return }
                navigation.collectionTabPath = [.library(id: newID)]
            }
            .onChange(of: isPhotosModeEnabled) { _, isEnabled in
                if !isEnabled, navigation.collectionTabPath.first == .photosLibrary {
                    navigation.collectionTabPath.removeAll()
                }
            }
        } else {
            navigationStack
                .onChange(of: isPhotosModeEnabled) { _, _ in
                    navigation.collectionTabPath.removeAll()
                }
        }
    }

    var navigationStack: some View {
        NavigationStack(path: $navigation.collectionTabPath) {
            Group {
                if isPhone {
                    LibrariesView()
                } else if isPhotosModeEnabled {
                    PhotosCollectionView()
                } else {
                    AlbumView()
                }
            }
            .navigationDestination(for: ViewPath.self, destination: { viewPath in
              Group {
                  switch viewPath {
                  case .library:
                      AlbumView()
                          .id(libraryManager.currentLibrary.id)
                  case .photosLibrary:
                      PhotosCollectionView()
                  case .recentlyDeleted:
                      RecentlyDeletedView()
                  case .album(let album):
                      AlbumView(currentAlbum: album)
                  case .picViewer(let namespace):
                      if let displayedPic = viewer.displayedPic {
                          PicViewer(pic: displayedPic)
                          .navigationTransition(.zoom(sourceID: viewer.displayedPicID,
                                                      in: namespace))
                      }
                  case .photosFolder(let wrapper):
                      PhotosFolderView(folder: wrapper.object)
                  case .photosAlbum(let wrapper):
                      PhotosAlbumContentView(collection: wrapper.object)
                  case .photosAssetViewer(let wrapper, let namespace):
                      PhotosAssetViewer(asset: wrapper.object)
                          .navigationTransition(.zoom(
                              sourceID: wrapper.object.localIdentifier,
                              in: namespace))
                  case .picViewerRestore:
                      if let displayedPic = viewer.displayedPic {
                          PicViewer(pic: displayedPic)
                      }
                  default: Color.clear
                  }
              }
              .macBackButton()
            })
        }
        .macSwipeBackContainer(depth: navigation.collectionTabPath.count)
    }
}
