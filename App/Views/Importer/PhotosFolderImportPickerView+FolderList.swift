import Engine
import Photos
import SwiftUI

extension PhotosFolderImportPickerView {

    var folderListView: some View {
        List {
            if items.isEmpty && hasFetched {
                ContentUnavailableView(
                    String(localized: "Import.Folder.Empty", table: "Import"),
                    systemImage: "folder"
                )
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
        .safeAreaInset(edge: .bottom) {
            if let folder {
                VStack(alignment: .center, spacing: 16.0) {
                    Button {
                        startFolderImport(folder)
                    } label: {
                        Text("Import.ImportFolder", tableName: "Import")
                            .bold()
                    }
                    .tint(.accent)
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.extraLarge)
                    .buttonSizing(.flexible)
                }
                .frame(maxWidth: .infinity)
                .padding(20.0)
            }
        }
        .onAppear {
            if !hasFetched {
                fetchFolders()
            }
        }
    }

    @ViewBuilder
    func folderRow(for folder: PHCollectionList) -> some View {
        NavigationLink(value: PHObjectWrapper(object: folder)) {
            HStack(spacing: 12.0) {
                PhotosPickerRowIcon(systemImage: "folder")
                VStack(alignment: .leading, spacing: 2.0) {
                    Text(folder.localizedTitle ?? String(localized: "Import.Albums.Untitled", table: "Import"))
                    Text("Import.FolderContents.\(albumCount(in: folder)).\(totalImageCount(in: folder))",
                         tableName: "Import")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .tint(.primary)
    }

    func albumRow(for collection: PHAssetCollection) -> some View {
        PhotosAlbumPickerRow(collection: collection)
            .foregroundStyle(.secondary)
    }
}
