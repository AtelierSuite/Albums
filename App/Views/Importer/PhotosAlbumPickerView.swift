import Engine
import Photos
import SwiftUI

struct PhotosAlbumPickerView: View {

    var folder: PHCollectionList?
    var selectedAlbum: Album?
    var onDismiss: () -> Void

    @State private var authorizationStatus: PHAuthorizationStatus = .notDetermined
    @State private var items: [PHCollectionItem] = []
    @State private var hasFetched: Bool = false

    var body: some View {
        Group {
            if folder != nil {
                albumListView
            } else {
                switch authorizationStatus {
                case .authorized, .limited:
                    albumListView
                case .denied, .restricted:
                    PhotosAccessDeniedView()
                default:
                    ProgressView()
                        .macSpinnerSize()
                        .task {
                            await requestAuthorization()
                        }
                }
            }
        }
        .navigationTitle(
            folder == nil
            ? String(localized: "Import.Albums", table: "Import")
            : (folder?.localizedTitle ?? String(localized: "Import.Albums.Untitled", table: "Import"))
        )
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: PHObjectWrapper<PHAssetCollection>.self) { wrapper in
            PhotosAssetGridView(
                collection: wrapper.object,
                selectedAlbum: selectedAlbum,
                onDismiss: onDismiss
            )
        }
        .navigationDestination(for: PHObjectWrapper<PHCollectionList>.self) { wrapper in
            PhotosAlbumPickerView(
                folder: wrapper.object,
                selectedAlbum: selectedAlbum,
                onDismiss: onDismiss
            )
        }
    }

    // MARK: - Album List

    private var albumListView: some View {
        List {
            if folder != nil && items.isEmpty && hasFetched {
                ContentUnavailableView(String(localized: "Import.Folder.Empty", table: "Import"), systemImage: "folder")
            } else {
                ForEach(items) { item in
                    switch item {
                    case .album(let collection):
                        albumRow(for: collection)
                    case .folder(let folder):
                        folderRow(for: folder)
                    }
                }
            }
        }
        .listStyle(.plain)
        .onAppear {
            if !hasFetched {
                fetchAlbums()
            }
        }
    }

    private func albumRow(for collection: PHAssetCollection) -> some View {
        NavigationLink(value: PHObjectWrapper(object: collection)) {
            PhotosAlbumPickerRow(collection: collection)
        }
        .tint(.primary)
    }

    @ViewBuilder
    private func folderRow(for folder: PHCollectionList) -> some View {
        NavigationLink(value: PHObjectWrapper(object: folder)) {
            HStack(spacing: 12.0) {
                PhotosPickerRowIcon(systemImage: "folder")
                Text(folder.localizedTitle ?? String(localized: "Import.Albums.Untitled", table: "Import"))
                Spacer()
            }
        }
        .tint(.primary)
    }

    // MARK: - Helpers

    private func requestAuthorization() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
    }

    private func fetchAlbums() {
        items = PhotosManager.collections(in: folder)
        hasFetched = true
    }
}
