import Engine
import SwiftUI

struct AlbumsView: View {

    @EnvironmentObject var navigation: NavigationManager
    @EnvironmentObject var libraryManager: LibraryManager

    @State var albums: [Album] = []
    @State private var lastDataVersion: Int = -1
    @State private var movePayload: LibraryMovePayload?
    @AppStorage(wrappedValue: AlbumViewStyle.mosaicGrid, "AlbumViewStyle",
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")) var style: AlbumViewStyle

    var body: some View {
        ZStack {
            NavigationStack(path: $navigation.albumsTabPath) {
                ScrollView(.vertical) {
                    AlbumsSection(albums: albums, style: style,
                                  isKeptOffline: { OfflineAlbums.contains($0.id) },
                                  onToggleOffline: {
                                      OfflineAlbums.toggle($0.id, in: DataActor.shared.collectionID)
                                  }) { album in
                        AlbumMoveMenu(album: album) {
                            refreshAlbumsIfNeeded(force: true)
                        } onOtherLibraries: {
                            movePayload = .album(album)
                        }
                    }
                }
                .navigationDestination(for: ViewPath.self) { viewPath in
                    Group {
                        if case .album(let album) = viewPath {
                            AlbumView(currentAlbum: album)
                        } else {
                            Color.clear
                        }
                    }
                    .macBackButton()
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
        .onChange(of: navigation.contentVersion) { _, _ in
            refreshAlbumsIfNeeded(force: true)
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
