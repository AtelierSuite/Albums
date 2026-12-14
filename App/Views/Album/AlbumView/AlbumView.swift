import AppIntents
import Engine
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct AlbumView: View {

    @Environment(\.colorScheme) var colorScheme
    @EnvironmentObject var navigation: NavigationManager
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(ViewerManager.self) var viewer

    @AppStorage(picViewStyleKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")) var picViewStyle: ViewStyle = .grid

    @Namespace var namespace

    @State var currentAlbum: Album?
    @State var albums: [Album] = []
    @State var hasFetchedAlbums: Bool = false
    @State var isConfirmingDeleteAlbum: Bool = false
    @State var albumPendingDeletion: Album?
    @State var isAddingAlbum: Bool = false
    @State var newAlbumName: String = ""
    @State var albumToRename: Album?
    @State var renameAlbumText: String = ""
    @State var albumSort: SortType = .nameAscending
    @State var albumSortState: SortType = .nameAscending
    @State var albumStyle: AlbumViewStyle = .mosaicGrid
    @State var albumStyleState: AlbumViewStyle = .mosaicGrid

    @State var pics: [Pic] = []
    @State var picCount: Int = 0
    @State var hasFetchedPicCount: Bool = false
    @State var hasFetchedPics: Bool = false
    @State var isConfirmingDeletePic: Bool = false
    @State var isConfirmingDeleteSelectedPics: Bool = false
    @State var picPendingDeletion: Pic?
    @State var isSelectingPics: Bool = false
    @State var selectedPics: [Pic] = []
    @State var isBrowsingAlbums: Bool = false
    @State var isBrowsingFolders: Bool = false
    @State var isFileImporterPresented: Bool = false
    @State var isPhotosPickerPresented: Bool = false
    @State var isVideosPickerPresented: Bool = false
    @State var selectedPhotoItems: [PhotosPickerItem] = []
    @State var selectedVideoItems: [PhotosPickerItem] = []
    @State var isImportingPhotos: Bool = false
    @State var picSortType: PicSortType = .dateAddedDescending
    @State var columnCount: Int = 4
    @State var albumColumnCount: Int = 4
    @State var hideSectionHeaders: Bool = false

    @State var totalAlbumCount: Int = 0
    @State var recentlyDeletedCount: Int = 0
    @State var backgroundImage: PlatformImage?
    @State var lastRefreshTime: Date = .distantPast
    @State var searchText: String = ""
    @State var searchResults: LibrarySearchResults?
    @State var isDuplicateCheckerPresented: Bool = false
    @State var isIntelligentSortPresented: Bool = false
    @State var hasCompletedInitialLoad: Bool = false
    @State var movePayload: LibraryMovePayload?
    @State var isPickingExportFolder: Bool = false
    @State var exportPayload: ExportPicsPayload?
    @State var highlightedPicID: String?

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var navigationTitleText: String {
        currentAlbum?.name ?? libraryManager.displayName(for: libraryManager.currentLibrary)
    }

    var navigationSubtitleText: String {
        if currentAlbum != nil {
            return libraryManager.currentLibrary.name
        }
        return ""
    }

    var body: some View {
        contentWithObservers
            .overlay(alignment: .top) {
                ToastOverlayView(priority: 0) {
                    navigation.signalDataChanged()
                }
            }
            .navigationTitle(navigationTitleText)
            .appEntityIdentifier(currentAlbum.map { EntityIdentifier(for: AlbumEntity.self, identifier: $0.id) })
            .navigationSubtitle(Text(verbatim: navigationSubtitleText))
            .searchable(text: $searchText, prompt: Text("Albums.Search.Library.Prompt", tableName: "Albums"))
            #if os(macOS)
            .modifier(MacAlbumMenuModifier(actions: AlbumMenuActions(
                options: viewOptions,
                createAlbum: { isAddingAlbum = true },
                importPhotos: { isPhotosPickerPresented = true },
                importVideos: { isVideosPickerPresented = true },
                browseAlbums: { isBrowsingAlbums = true },
                selectFolder: { isBrowsingFolders = true },
                importFiles: { presentFileImporter() },
                findDuplicates: { isDuplicateCheckerPresented = true },
                sortIntelligently: { isIntelligentSortPresented = true }
            )))
            #endif
    }

    var viewOptions: AlbumViewOptions {
        AlbumViewOptions(
            albumStyle: $albumStyleState,
            albumSort: $albumSortState,
            picSort: $picSortType,
            picStyle: $picViewStyle,
            hideSectionHeaders: $hideSectionHeaders
        )
    }

    var contentWithReveal: some View {
        ScrollViewReader { proxy in
            mainContent
                .onChange(of: hasFetchedPics) { _, _ in
                    revealPicIfNeeded(with: proxy)
                }
                .onChange(of: navigation.picRevealRequest) { _, _ in
                    revealPicIfNeeded(with: proxy)
                }
        }
    }

    var contentWithSheets: some View {
        contentWithReveal
            .toolbar {
                toolbarContent
            }
            .modifier(AlbumViewSheets(
                isAddingAlbum: $isAddingAlbum,
                newAlbumName: $newAlbumName,
                albumToRename: $albumToRename,
                renameAlbumText: $renameAlbumText,
                isBrowsingAlbums: $isBrowsingAlbums,
                isBrowsingFolders: $isBrowsingFolders,
                isImportingPhotos: $isImportingPhotos,
                currentAlbum: currentAlbum,
                onAlbumDismiss: { refreshAlbumsAndSet() },
                onBrowseAlbumsDismiss: {
                    Task.detached(priority: .userInitiated) {
                        await refreshData()
                    }
                },
                onImportDismiss: {
                    Task.detached(priority: .userInitiated) {
                        await refreshData()
                    }
                }
            ))
            .modifier(AlbumMediaImportModifier(
                isPhotosPickerPresented: $isPhotosPickerPresented,
                selectedPhotoItems: $selectedPhotoItems,
                isVideosPickerPresented: $isVideosPickerPresented,
                selectedVideoItems: $selectedVideoItems,
                isFileImporterPresented: $isFileImporterPresented,
                onPhotosSelected: { importSelectedPhotos($0) },
                onVideosSelected: { importSelectedVideos($0) },
                onFilesImported: { importLoadedFiles($0) }
            ))
            .sheet(isPresented: $isDuplicateCheckerPresented) {
                Group {
                    if let currentAlbum {
                        DuplicateScanView(scanScope: .album(currentAlbum))
                    } else {
                        DuplicateScanView(scanScope: .picsNotInAlbums)
                    }
                }
                .phonePresentationDetents([.medium, .large])
                .macSheetSizing()
                .interactiveDismissDisabled()
            }
            .onChange(of: isDuplicateCheckerPresented) { _, isPresented in
                if !isPresented {
                    Task {
                        await refreshData()
                    }
                }
            }
            .sheet(isPresented: $isIntelligentSortPresented) {
                Group {
                    if let currentAlbum {
                        IntelligentSortView(scope: .album(currentAlbum))
                    } else {
                        IntelligentSortView(scope: .root)
                    }
                }
                .phonePresentationDetents([.medium, .large])
                .macSheetSizing()
                .interactiveDismissDisabled()
            }
            .onChange(of: isIntelligentSortPresented) { _, isPresented in
                if !isPresented {
                    Task {
                        await refreshData()
                    }
                }
            }
            .sheet(item: $movePayload) { payload in
                MoveToLibrarySheet(payload: payload,
                                   sourceID: DataActor.shared.collectionID) {
                    switch payload {
                    case .album: refreshAlbumsAndSet()
                    case .pics: refreshDataAfterPicMoved()
                    }
                }
                .environmentObject(libraryManager)
                .macSheetSizing()
            }
            .sheet(item: $exportPayload) { payload in
                ExportPicsView(payload: payload) {
                    selectedPics.removeAll()
                }
            }
            .background {
                Color.clear
                    .fileImporter(isPresented: $isPickingExportFolder,
                                  allowedContentTypes: [.folder]) { result in
                        if case .success(let folderURL) = result, !selectedPics.isEmpty {
                            exportPayload = ExportPicsPayload(
                                pics: selectedPics,
                                destination: .files(folderURL),
                                collectionID: DataActor.shared.collectionID
                            )
                        }
                    }
            }
            .modifier(AlbumViewDialogs(
                isConfirmingDeleteAlbum: $isConfirmingDeleteAlbum,
                isConfirmingDeletePic: $isConfirmingDeletePic,
                isConfirmingDeleteSelectedPics: $isConfirmingDeleteSelectedPics,
                albumPendingDeletion: $albumPendingDeletion,
                picPendingDeletion: $picPendingDeletion,
                selectedPicsCount: selectedPics.count,
                onConfirmDeleteAlbum: { confirmDeleteAlbum(deletingContents: $0) },
                onConfirmDeletePic: { confirmDeletePic() }
            ))
    }

    var contentWithObservers: some View {
        contentWithSheets
            .task {
                await loadPreferences()
                albumStyleState = albumStyle
                albumSortState = albumSort
                await refreshData()
                hasCompletedInitialLoad = true
            }
            .onAppear {
                if hasCompletedInitialLoad {
                    Task {
                        await refreshData()
                    }
                } else {
                    Task {
                        await refreshRecentlyDeletedCount()
                    }
                }
            }
            .task(id: currentAlbum.map { "\($0.id)-\($0.hasCoverPhoto)-\($0.coverPhoto != nil)" }) {
                await updateBackgroundImage()
            }
            .onChange(of: albumStyleState) { _, newValue in
                albumStyle = newValue
                guard hasCompletedInitialLoad else { return }
                savePreference()
            }
            .onChange(of: albumSortState) { _, newValue in
                albumSort = newValue
            }
            .onChange(of: albumSort) { _, _ in
                guard hasCompletedInitialLoad else { return }
                savePreference()
                refreshAlbumsAndSet()
            }
            .onChange(of: picSortType) { _, _ in
                guard hasCompletedInitialLoad else { return }
                savePreference()
                refreshPicsAndSet()
            }
            .onChange(of: columnCount) { _, _ in
                guard hasCompletedInitialLoad else { return }
                savePreference()
            }
            .onChange(of: albumColumnCount) { _, _ in
                guard hasCompletedInitialLoad else { return }
                savePreference()
            }
            .onChange(of: hideSectionHeaders) { _, _ in
                guard hasCompletedInitialLoad else { return }
                savePreference()
            }
            .onAppActivation {
                let now = Date.now
                guard now.timeIntervalSince(lastRefreshTime) > 5.0 else { return }
                lastRefreshTime = now
                Task.detached(priority: .userInitiated) {
                    await refreshData()
                }
            }
#if DEBUG
            .onChange(of: pics.count) { _, _ in
                openScreenshotTargetsIfNeeded()
            }
#endif
            .onChange(of: navigation.dataVersion) { _, _ in
                Task.detached(priority: .userInitiated) {
                    await reloadPreferencesAndRefreshData()
                }
            }
            .task(id: [searchText, String(navigation.dataVersion)]) {
                await searchLibrary(matching: searchText)
            }
    }

    var mainContent: some View {
        ZStack {
            if let backgroundImage {
                Canvas { context, size in
                    let image = context.resolve(Image(platformImage: backgroundImage))
                    let imageSize = image.size
                    let scale = max(size.width / imageSize.width,
                                    size.height / imageSize.height)
                    let drawSize = CGSize(width: imageSize.width * scale,
                                          height: imageSize.height * scale)
                    let origin = CGPoint(x: (size.width - drawSize.width) / 2,
                                         y: (size.height - drawSize.height) / 2)
                    context.opacity = 0.25
                    context.draw(image, in: CGRect(origin: origin, size: drawSize))
                }
                .ignoresSafeArea()
                .transition(.opacity.animation(.smooth.speed(2.0)))
            }

            if hideSectionHeaders && !isSearching
                && hasFetchedAlbums && albums.isEmpty
                && hasFetchedPicCount && picCount == 0
                && (currentAlbum != nil || recentlyDeletedCount == 0) {
                ContentUnavailableView(
                    String(localized: "Albums.Empty", table: "Albums"),
                    systemImage: "photo.on.rectangle.angled"
                )
            } else {
                ScrollView(.vertical) {
                    if !isSearching {
                        VStack(alignment: .leading, spacing: 0.0) {
                            if !isSelectingPics {
                                VStack(alignment: .leading, spacing: 0.0) {
                                    albumSection
                                    if !hideSectionHeaders || hasAlbumItems {
                                        Spacer()
                                            .frame(height: 20.0)
                                    }
                                }
                                .transition(.opacity.animation(.smooth.speed(2.0)))
                            }
                            picsSection
                        }
                        .padding(.top, (hideSectionHeaders && !hasAlbumItems) ? 0.0 : 20.0)
                        .animation(.smooth.speed(2.0), value: hideSectionHeaders)
                    } else {
                        LibrarySearchResultsView(
                            namespace: namespace,
                            results: searchResults,
                            libraryName: libraryManager.displayName(for: libraryManager.currentLibrary)
                        ) { pic, pics in
                            openPic(pic, in: pics)
                        }
                        .padding(.top, 20.0)
                    }
                }
                .scrollEdgeEffectStyle(.soft, for: .all)
            }
        }
        .dropDestination(forDrops: { items in
            importDrops(items)
        })
    }
}
