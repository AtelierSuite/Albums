import Engine
import Photos
import SwiftUI

struct MainSplitView: View {

    @EnvironmentObject var navigation: NavigationManager
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(ViewerManager.self) var viewer
    @Environment(PhotosManager.self) var photosManager
    @Environment(PhotosViewerManager.self) var photosViewer
    @Environment(ConcurrencyManager.self) var concurrency
    @Environment(ImageMigrationManager.self) var imageMigration
    @Namespace var namespace

    @AppStorage("PhotosModeEnabled",
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")) var isPhotosModeEnabled: Bool = false

    @State var albums: [Album] = []
    @State var photosItems: [PHCollectionItem] = []
    @State var selectedView: ViewPath? = .collection
    @State var isSettingsPresented: Bool = false
#if os(macOS)
    @State var isCreatingLibrary: Bool = false
    @State var libraryToEdit: PicLibrary?
    @State var isEditingPhotosLibrary: Bool = false
#else
    @State var isLibraryManagerPresented: Bool = false
#endif


    var body: some View {
        splitView
        .task {
            if isPhotosModeEnabled {
                photosItems = photosManager.fetchTopLevelCollections()
            } else {
                do {
                    albums = try await DataActor.shared.albumsWithCounts(in: nil, sortedBy: .nameAscending)
                    await AlbumCoverCache.shared.loadCovers(for: albums)
                } catch {
                    debugPrint(error.localizedDescription)
                }
            }
        }
        .onChange(of: isPhotosModeEnabled) { _, newValue in
            selectedView = .collection
            if newValue {
                photosItems = photosManager.fetchTopLevelCollections()
            } else {
                photosItems = []
                Task {
                    do {
                        albums = try await DataActor.shared.albumsWithCounts(in: nil, sortedBy: .nameAscending)
                        await AlbumCoverCache.shared.loadCovers(for: albums)
                    } catch {
                        debugPrint(error.localizedDescription)
                    }
                }
            }
        }
        .onChange(of: navigation.dataVersion) { _, _ in
            albums = []
            selectedView = .collection
            viewer.displayedPic = nil
            viewer.displayedImage = nil
            viewer.displayedThumbnail = nil
            viewer.allPics = []
            Task {
                if isPhotosModeEnabled {
                    photosItems = photosManager.fetchTopLevelCollections()
                } else {
                    do {
                        albums = try await DataActor.shared.albumsWithCounts(in: nil, sortedBy: .nameAscending)
                        await AlbumCoverCache.shared.loadCovers(for: albums)
                    } catch {
                        debugPrint(error.localizedDescription)
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dataActorDidMutateLocally)) { _ in
            guard !isPhotosModeEnabled else { return }
            Task {
                do {
                    let updated = try await DataActor.shared.albumsWithCounts(in: nil, sortedBy: .nameAscending)
                    albums = updated
                    if case .album(let current) = selectedView,
                       let match = updated.first(where: { $0.id == current.id }) {
                        selectedView = .album(album: match)
                    }
                    await AlbumCoverCache.shared.loadCovers(for: updated)
                } catch {
                    debugPrint(error.localizedDescription)
                }
            }
        }
        .onChange(of: navigation.picRevealRequest) { _, request in
            if request != nil {
                selectedView = .collection
            }
        }
#if os(macOS)
        .onChange(of: navigation.collectionTabPath) { _, path in
            if !path.isEmpty, selectedView != .collection {
                selectedView = .collection
            }
        }
#endif
        .sheet(isPresented: $isSettingsPresented) {
            SettingsView()
                .macSheetSizing()
        }
#if !os(macOS)
        .sheet(isPresented: $isLibraryManagerPresented) {
            LibraryManagerSheet()
                .environmentObject(libraryManager)
                .environmentObject(navigation)
                .environment(concurrency)
                .environment(imageMigration)
                .macSheetSizing()
        }
#endif
    }

    @ViewBuilder var splitView: some View {
#if os(macOS)
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 180.0, ideal: 220.0, max: 280.0)
        } detail: {
            content
                .background {
                    WindowTitleUpdater(title: columnTitle)
                }
        }
#else
        threeColumnSplit
#endif
    }

    @ViewBuilder var threeColumnSplit: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 150.0, ideal: 200.0, max: 250.0)
        } content: {
            content
                .navigationSplitViewColumnWidth(min: 300.0, ideal: 375.0, max: 500.0)
        } detail: {
            detail
        }
    }

    #if os(macOS)
    var columnTitle: String {
        switch selectedView {
        case .albums: String(localized: "ViewTitle.Albums")
        case .pics: String(localized: "ViewTitle.Pics")
        case .album(let album): album.name
        case .photosAlbum(let wrapper): wrapper.collection.localizedTitle ?? ""
        case .photosFolder(let wrapper): wrapper.collectionList.localizedTitle ?? ""
        default: isPhotosModeEnabled
            ? String(localized: "ViewTitle.Photos")
            : libraryManager.displayName(for: libraryManager.currentLibrary)
        }
    }
    #endif

    var sidebar: some View {
        List(selection: $selectedView) {
#if os(macOS)
                LibrariesSidebarSection(isCreatingLibrary: $isCreatingLibrary,
                                        libraryToEdit: $libraryToEdit,
                                        isEditingPhotos: $isEditingPhotosLibrary)
#else
                Section {
                    LibrarySwitcherMenu(
                        isLibraryManagerPresented: $isLibraryManagerPresented
                    )
                }
#endif
                Section {
                    NavigationLink(value: ViewPath.collection) {
                        Label {
                            Text(isPhotosModeEnabled
                                 ? String(localized: "ViewTitle.Photos")
                                 : String(localized: "ViewTitle.Collection"))
                        } icon: {
                            Image(systemName: isPhotosModeEnabled ? "photo.on.rectangle" : "house.fill")
                        }
                    }
                    if !isPhotosModeEnabled {
                        NavigationLink(value: ViewPath.albums) {
                            Label {
                                Text("ViewTitle.Albums")
                            } icon: {
                                Image(systemName: "rectangle.stack.fill")
                            }
                        }
                        NavigationLink(value: ViewPath.pics) {
                            Label {
                                Text("ViewTitle.Pics")
                            } icon: {
                                Image(systemName: "photo.on.rectangle.angled")
                            }
                        }
                    }
#if os(iOS)
                    Button {
                        isSettingsPresented = true
                    } label: {
                        Label("ViewTitle.Settings", systemImage: "gearshape")
                    }
#endif
                }
                if isPhotosModeEnabled {
                    Section {
                        ForEach(photosItems) { item in
                            switch item {
                            case .album(let collection):
                                NavigationLink(value: ViewPath.photosAlbum(
                                    album: PHAssetCollectionWrapper(collection: collection))) {
                                    Label {
                                        Text(collection.localizedTitle ?? String(
                                            localized: "Import.Albums.Untitled", table: "Import"))
                                    } icon: {
                                        Image(systemName: "rectangle.stack")
                                    }
                                }
                            case .folder(let folder):
                                NavigationLink(value: ViewPath.photosFolder(
                                    folder: PHCollectionListWrapper(collectionList: folder))) {
                                    Label {
                                        Text(folder.localizedTitle ?? String(
                                            localized: "Import.Albums.Untitled", table: "Import"))
                                    } icon: {
                                        Image(systemName: "folder")
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Shared.Albums")
                    }
                } else {
                    Section {
                        ForEach(albums) { album in
                            NavigationLink(value: ViewPath.album(album: album)) {
#if os(macOS)
                                HStack(spacing: 6.0) {
                                    SidebarAlbumIcon(album: album)
                                    Text(album.name)
                                        .lineLimit(1)
                                }
#else
                                Label {
                                    Text(album.name)
                                } icon: {
                                    SidebarAlbumIcon(album: album)
                                }
#endif
                            }
                        }
                    } header: {
                        Text("Shared.Albums")
                    }
                }
            }
        .listStyle(.sidebar)
#if os(macOS)
        .modifier(LibrariesSidebarPresentations(isCreatingLibrary: $isCreatingLibrary,
                                                libraryToEdit: $libraryToEdit,
                                                isEditingPhotos: $isEditingPhotosLibrary))
#endif
    }

    var content: some View {
        Group {
            switch selectedView {
            case .collection: CollectionView()
            case .albums: AlbumsView()
            case .pics: PicsView()
            case .album(let album): AlbumNavigationStack(album: album)
            case .photosAlbum(let wrapper):
                NavigationStack {
                    PhotosAlbumContentView(collection: wrapper.collection)
                }
            case .photosFolder(let wrapper):
                NavigationStack {
                    PhotosFolderView(folder: wrapper.collectionList)
                        .navigationDestination(for: ViewPath.self) { viewPath in
                            Group {
                                switch viewPath {
                                case .photosFolder(let innerWrapper):
                                    PhotosFolderView(folder: innerWrapper.collectionList)
                                case .photosAlbum(let innerWrapper):
                                    PhotosAlbumContentView(collection: innerWrapper.collection)
                                default: Color.clear
                                }
                            }
                            .macBackButton()
                        }
                }
                .macSwipeBackContainer()
            default: Color.clear
            }
        }
    }

    @ViewBuilder var detail: some View {
        if isPhotosModeEnabled {
            if let asset = photosViewer.displayedAsset {
                PhotosAssetViewer(asset: asset)
                    .id(asset.localIdentifier)
            } else {
                ContentUnavailableView("Shared.SelectAPhoto", systemImage: "photo.on.rectangle.angled")
            }
        } else {
            if let pic = viewer.displayedPic {
                PicViewer(pic: pic)
                    .id(pic.id)
            } else {
                ContentUnavailableView("Shared.SelectAPic", systemImage: "photo.on.rectangle.angled")
            }
        }
    }
}
struct SidebarAlbumIcon: View {

    var album: Album

    @State private var coverImage: Image?
    @State private var loadedToken: AlbumCoverCache.InvalidationToken?

#if os(macOS)
    private let iconSize: CGFloat = 18.0
    private let cornerRadius: CGFloat = 4.0
#else
    private let iconSize: CGFloat = 32.0
    private let cornerRadius: CGFloat = 7.0
#endif

    var body: some View {
        Color.clear
            .frame(width: iconSize, height: iconSize)
            .overlay {
                if let coverImage {
                    coverImage
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(platformImage: PlatformImage(named: "Album.Generic")!)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            .onAppear {
                loadFromCache()
            }
            .onChange(of: album.id) {
                coverImage = nil
                loadedToken = nil
                loadFromCache()
            }
            .onChange(of: AlbumCoverCache.shared.version) {
                guard !loadFromCache(), let loadedToken,
                      loadedToken != AlbumCoverCache.shared.invalidationToken(forAlbumID: album.id) else { return }
                Task {
                    await AlbumCoverCache.shared.loadCover(for: album)
                }
            }
    }

    @discardableResult
    private func loadFromCache() -> Bool {
        guard let cached = AlbumCoverCache.shared.images(forAlbumID: album.id) else { return false }
        coverImage = cached.primary
        loadedToken = AlbumCoverCache.shared.invalidationToken(forAlbumID: album.id)
        return true
    }
}
