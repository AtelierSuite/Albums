import Engine
import SwiftUI

struct PicsView: View {

    @EnvironmentObject var navigation: NavigationManager
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(ViewerManager.self) var viewer

    @AppStorage(picViewStyleKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")) var picViewStyle: ViewStyle = .grid

    @Namespace var namespace

    @State var pics: [Pic] = []
    @State var picToRename: Pic?
    @State private var movePayload: LibraryMovePayload?
    @State var viewerManager = ViewerManager()

    var body: some View {
        ZStack {
            NavigationStack(path: $navigation.picsTabPath) {
                ScrollView(.vertical) {
                    PicsGrid(namespace: namespace,
                             pics: pics,
                             isSelecting: .constant(false),
                             enableSelection: false,
                             style: picViewStyle) { pic in
                        if UIDevice.current.userInterfaceIdiom == .phone {
                            viewer.setDisplay(pic, in: pics, allowsPinning: false) { [navigation] in
                                navigation.push(.picViewer(namespace: namespace), for: .pics)
                            }
                        } else {
#if os(macOS)
                            ViewerWindowController.open(.pic(selectedID: pic.id, siblingIDs: pics.map(\.id),
                                                             allowsPinning: false))
#else
                            viewer.setDisplay(pic, in: pics, allowsPinning: false) { }
#endif
                        }
                    } selectedCount: {
                        return 0
                    } onRename: { pic in
                        picToRename = pic
                    } moveMenu: { pic in
                        PicMoveMenu(
                            title: "Shared.MoveTo",
                            systemImage: "tray.and.arrow.down",
                            pics: [pic],
                            containingAlbum: pic.containingAlbumID.flatMap {
                                AlbumHierarchyCache.shared.album(for: $0)
                            },
                            totalAlbumCount: 0
                        ) {
                            refreshPics()
                        } onOtherLibraries: {
                            movePayload = .pics([pic])
                        }
                    }
                }
                .toolbar {
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        ToolbarItem(placement: .topBarTrailing) {
                            HStack(alignment: .center, spacing: 8.0) {
                                Text("\(pics.count)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .navigationTitle("ViewTitle.Pics")
            }
            .onAppear {
                refreshPics()
            }
            .onAppActivation {
                refreshPics()
            }
            .onChange(of: navigation.dataVersion) { _, _ in
                refreshPics()
            }
            .sheet(item: $picToRename) {
                refreshPics()
            } content: { pic in
                RenamePicView(pic: pic)
                    .macSheetSizing()
            }
            .sheet(item: $movePayload) { payload in
                MoveToLibrarySheet(payload: payload, sourceID: DataActor.shared.collectionID) {
                    refreshPics()
                }
                .environmentObject(libraryManager)
                .macSheetSizing()
            }
        }
    }

    func refreshPics() {
        Task.detached(priority: .userInitiated) {
            do {
                let pics = try await DataActor.shared.pics()
                await MainActor.run {
                    doWithAnimation {
                        self.pics = pics
                    }
                }
            } catch {
                debugPrint(error.localizedDescription)
            }
        }
    }
}
