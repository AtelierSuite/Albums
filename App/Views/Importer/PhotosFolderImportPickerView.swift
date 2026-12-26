import Engine
import Photos
import SwiftUI

struct PhotosFolderImportPickerView: View {

    var folder: PHCollectionList?
    var selectedAlbum: Album?
    var onDismiss: () -> Void

    @State var authorizationStatus: PHAuthorizationStatus = .notDetermined
    @State var items: [PHCollectionItem] = []
    @State var hasFetched: Bool = false

    @State var isImporting: Bool = false
    @State var isImportCompleted: Bool = false
    @State var importCompletedCount: Int = 0
    @State var importFailedCount: Int = 0

    var body: some View {
        Group {
            if isImportCompleted {
                VStack {
                    StatusView(type: .success, title: .importCompleted(count: importCompletedCount),
                               message: importFailedCount > 0
                                   ? .custom("Import.Failed.\(importFailedCount)", tableName: "Import")
                                   : nil)
                    Button {
                        onDismiss()
                    } label: {
                        Text("Shared.OK")
                            .bold()
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.extraLarge)
                    .buttonSizing(.flexible)
                    .padding(20.0)
                }
            } else if isImporting {
                VStack(spacing: 0.0) {
                    ImportStatusView()
                    ImportCancelButton()
                }
            } else if folder != nil {
                folderListView
            } else {
                switch authorizationStatus {
                case .authorized, .limited:
                    folderListView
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
        .navigationBarBackButtonHidden(isImporting || isImportCompleted)
        .navigationDestination(for: PHObjectWrapper<PHCollectionList>.self) { wrapper in
            PhotosFolderImportPickerView(
                folder: wrapper.object,
                selectedAlbum: selectedAlbum,
                onDismiss: onDismiss
            )
        }
    }
}
