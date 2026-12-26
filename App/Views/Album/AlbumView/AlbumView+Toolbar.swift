import Engine
import SwiftUI
import TipKit

extension AlbumView {

#if os(macOS)
    private var selectionPlacement: ToolbarItemPlacement { .topBarTrailing }
    private var selectionSpacing: SpacerSizing { .fixed }
#else
    private var selectionPlacement: ToolbarItemPlacement { .bottomBar }
    private var selectionSpacing: SpacerSizing { .flexible }
#endif

    @ToolbarContentBuilder
    var toolbarContent: some ToolbarContent {
        if isSelectingPics {
            ToolbarItemGroup(placement: selectionPlacement) {
                Button {
                    startOrStopSelectingPics()
                } label: {
                    Image(systemName: "xmark")
                }
            }
            ToolbarSpacer(selectionSpacing, placement: selectionPlacement)
            ToolbarItemGroup(placement: selectionPlacement) {
                selectedPicsShareMenu
                selectedPicsActionsMenu
                Text("Shared.Selected.\(selectedPics.count)")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .fixedSize()
                Button("Shared.Delete", systemImage: "trash", role: .destructive) {
                    deletePics()
                }
                .disabled(selectedPics.isEmpty)
                .tint(.red)
            }
            ToolbarSpacer(selectionSpacing, placement: selectionPlacement)
            ToolbarItemGroup(placement: selectionPlacement) {
                Button {
                    selectOrDeselectAllPics()
                } label: {
                    if pics.count == selectedPics.count {
                        Label("Shared.DeselectAll", image: "checkmark.circle.slash")
                    } else {
                        Label("Shared.SelectAll", systemImage: "checkmark.circle")
                    }
                }
            }
        } else {
            if UIDevice.current.userInterfaceIdiom != .phone {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Shared.Select") {
                        startOrStopSelectingPics()
                    }
                    .disabled(pics.isEmpty)
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
#if os(macOS)
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(String(localized: "Duplicates.FindDuplicates", table: "Photos"),
                       systemImage: "photo.stack") {
                    isDuplicateCheckerPresented = true
                }
                .accessibilityIdentifier("findDuplicates")
                Button(String(localized: "Sort.SortIntelligently", table: "Photos"),
                       systemImage: "wand.and.stars") {
                    isIntelligentSortPresented = true
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
#endif
            ToolbarItemGroup(placement: .topBarTrailing) {
                importMenu
                    .popoverTip(ImportTip(), arrowEdge: .top) { _ in
                        NewAlbumTip.hasSeenImportTip = true
                    }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Shared.Create", systemImage: "rectangle.stack.badge.plus") {
                    isAddingAlbum = true
                }
                .popoverTip(NewAlbumTip(), arrowEdge: .top) { _ in
                    LibrariesTip.hasSeenNewAlbumTip = true
                }
            }
            if UIDevice.current.userInterfaceIdiom == .phone {
                ToolbarItemGroup(placement: .bottomBar) {
                    filterMenu
                }
                ToolbarSpacer(.fixed, placement: .bottomBar)
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
                ToolbarSpacer(.fixed, placement: .bottomBar)
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Shared.Select") {
                        startOrStopSelectingPics()
                    }
                    .disabled(pics.isEmpty)
                }
            }
        }
    }

    @ViewBuilder
    var selectedPicsShareMenu: some View {
        Menu("Shared.Share", systemImage: "square.and.arrow.up") {
            Button(String(localized: "Share.SaveToPhotos", table: "Albums"),
                   systemImage: "photo.on.rectangle.angled") {
                exportPayload = ExportPicsPayload(
                    pics: selectedPics,
                    destination: .photos,
                    collectionID: DataActor.shared.collectionID
                )
            }
            Button(String(localized: "Share.SaveToFiles", table: "Albums"),
                   systemImage: "folder") {
                isPickingExportFolder = true
            }
        }
        .disabled(selectedPics.isEmpty)
    }

    @ViewBuilder
    var selectedPicsActionsMenu: some View {
        Menu("Shared.More", systemImage: "ellipsis") {
            PicMoveMenu(title: "Shared.Move", systemImage: "tray.full",
                        pics: selectedPics, containingAlbum: currentAlbum) {
                refreshDataAfterPicMoved()
            } onOtherLibraries: {
                movePayload = .pics(selectedPics)
            }
            PinButton(isPinned: selectedPics.allSatisfy(\.isPinned)) {
                togglePin(for: selectedPics)
            }
        }
        .disabled(selectedPics.isEmpty)
    }

    @ViewBuilder
    var filterMenu: some View {
        Menu {
            Button(String(localized: "Duplicates.FindDuplicates", table: "Photos"),
                   systemImage: "photo.stack") {
                isDuplicateCheckerPresented = true
            }
            .accessibilityIdentifier("findDuplicates")
            Button(String(localized: "Sort.SortIntelligently", table: "Photos"),
                   systemImage: "wand.and.stars") {
                isIntelligentSortPresented = true
            }
            Section(String(localized: "Albums.Albums", table: "Albums")) {
                AlbumViewStylePicker(selection: $albumStyle)
                AlbumSortPicker(selection: $albumSort)
            }
            Section(String(localized: "Albums.Pics", table: "Albums")) {
                PicViewStylePicker(selection: $picViewStyle)
                PicSortPicker(selection: $picSortType)
            }
            Section {
                Toggle(String(localized: "Albums.HideHeaders", table: "Albums"),
                       isOn: $hideSectionHeaders)
            }
        } label: {
            Label("Shared.Filter", systemImage: "line.3.horizontal.decrease")
        }
        .accessibilityIdentifier("filterMenu")
        .menuActionDismissBehavior(.disabled)
        .menuOrder(.fixed)
    }

    @ViewBuilder
    var importMenu: some View {
        Menu("Shared.Import", systemImage: "square.and.arrow.down.on.square") {
            Section(String(localized: "Import.Section.FromPhotosApp", table: "Import")) {
                Button {
                    isPhotosPickerPresented = true
                } label: {
                    Label(String(localized: "Import.SelectPhotos", table: "Import"),
                          systemImage: "photo.on.rectangle.angled")
                }
                Button {
                    isVideosPickerPresented = true
                } label: {
                    Label(String(localized: "Import.SelectVideos", table: "Import"),
                          systemImage: "video")
                }
                Button {
                    isBrowsingAlbums = true
                } label: {
                    Label(String(localized: "Import.BrowseAlbums", table: "Import"),
                          systemImage: "rectangle.stack")
                }
                Button {
                    isBrowsingFolders = true
                } label: {
                    Label(String(localized: "Import.SelectFolder", table: "Import"),
                          systemImage: "folder")
                }
            }
            Section(String(localized: "Import.Section.FromFilesApp", table: "Import")) {
                Button {
                    presentFileImporter()
                } label: {
                    Label(String(localized: "Import.SelectFromFiles", table: "Import"),
                          systemImage: "document")
                }
            }
        }
    }
}
