import Photos
import SwiftUI

struct PhotosFolderPickerView: View {

    @Environment(PhotosManager.self) var photosManager

    let album: PHAssetCollection
    var onMoved: () -> Void

    @State private var folders: [PHCollectionList] = []
    @State private var hasFetched: Bool = false
    @State private var hasFailed: Bool = false

    var body: some View {
        Form {
            if hasFetched {
                if folders.isEmpty {
                    Text("Photos.NoFolders", tableName: "Photos")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(folders, id: \.localIdentifier) { folder in
                        Button {
                            Task {
                                do {
                                    try await photosManager.moveAlbum(album, into: folder)
                                    onMoved()
                                } catch {
                                    debugPrint(error.localizedDescription)
                                    hasFailed = true
                                }
                            }
                        } label: {
                            Label(folder.localizedTitle ?? String(localized: "Import.Albums.Untitled", table: "Import"),
                                  systemImage: "folder")
                        }
                        .formRowButton()
                    }
                }
            } else {
                ProgressView()
                    .macSpinnerSize()
                    .frame(maxWidth: .infinity)
            }
        }
        .formStyle(.grouped)
        .photosChangeFailedAlert(isPresented: $hasFailed)
        .onAppear {
            if !hasFetched {
                fetchFolders()
            }
        }
    }

    private func fetchFolders() {
        folders = photosManager.fetchTopLevelCollections().compactMap { item in
            if case .folder(let folder) = item { folder } else { nil }
        }
        hasFetched = true
    }
}
