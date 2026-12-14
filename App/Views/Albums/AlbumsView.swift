import Engine
import SwiftUI

struct AlbumsView: View {

    @EnvironmentObject var navigation: NavigationManager
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(ViewerManager.self) var viewer

    @Namespace var namespace

    @State var albums: [Album] = []
    @State private var lastDataVersion: Int = -1
    @State private var movePayload: LibraryMovePayload?
    @AppStorage(wrappedValue: AlbumViewStyle.mosaicGrid, "AlbumViewStyle",
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")) var style: AlbumViewStyle

    @State var viewerManager = ViewerManager()

    var body: some View {
        ZStack {
            NavigationStack(path: $navigation.albumsTabPath) {
                ScrollView(.vertical) {
                    AlbumsSection(albums: albums, style: style,
                                  isKeptOffline: { OfflineAlbums.contains($0.id) },
                                  onToggleOffline: {
                                      OfflineAlbums.toggle($0.id, in: DataActor.shared.collectionID)
                                  }) { album in
                        AlbumMoveMenu(album: album, totalAlbumCount: albums.count) {
                            refreshAlbumsIfNeeded(force: true)
                        } onOtherLibraries: {
                            movePayload = .album(album)
                        }
                    }
                }
                .navigationDestination(for: ViewPath.self) { viewPath in
                    Group {
                        switch viewPath {
                        case .album(let album):
                            AlbumView(currentAlbum: album)
                        case .picViewer(let namespace):
                            if let displayedPic = viewer.displayedPic {
                                if #available(iOS 18, *) {
                                    PicViewer(pic: displayedPic)
                                        .navigationTransition(.zoom(
                                            sourceID: viewer.displayedPicID,
                                            in: namespace))
                                } else {
                                    PicViewer(pic: displayedPic)
                                }
                            }
                        case .picViewerRestore:
                            if let displayedPic = viewer.displayedPic {
                                PicViewer(pic: displayedPic)
                            }
                        default: Color.clear
                        }
                    }
                    .macBackButton()
                }
                .toolbar {
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        ToolbarItem(placement: .topBarTrailing) {
                            HStack(alignment: .center, spacing: 8.0) {
                                Text("\(albums.count)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .navigationTitle("ViewTitle.Albums")
            }
            .macSwipeBackContainer(depth: navigation.albumsTabPath.count)
        }
        .onAppear {
            refreshAlbumsIfNeeded()
        }
        .onAppActivation {
            refreshAlbumsIfNeeded()
        }
        .onChange(of: navigation.dataVersion) { _, _ in
            refreshAlbumsIfNeeded()
        }
        .sheet(item: $movePayload) { payload in
            MoveToLibrarySheet(payload: payload, sourceID: DataActor.shared.collectionID) {
                refreshAlbumsIfNeeded(force: true)
            }
            .environmentObject(libraryManager)
            .macSheetSizing()
        }
    }

    func refreshAlbumsIfNeeded(force: Bool = false) {
        let currentVersion = navigation.dataVersion
        guard force || currentVersion != lastDataVersion || albums.isEmpty else { return }
        lastDataVersion = currentVersion
        Task.detached(priority: .userInitiated) {
            do {
                let albums = try await DataActor.shared.albumsWithCounts(sortedBy: .nameAscending)
                await MainActor.run {
                    doWithAnimation {
                        self.albums = albums
                    }
                }
                await AlbumCoverCache.shared.loadCovers(for: albums)
            } catch {
                debugPrint(error.localizedDescription)
            }
        }
    }
}
