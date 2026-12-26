import Engine
import Photos
import SwiftUI

// MARK: - Sheets

extension PhotosFolderView {
    @ViewBuilder
    var photosNewAlbumInFolderAlert: some View {
        TextField(String(localized: "Albums.Create.Placeholder", table: "Albums"), text: $newAlbumName)
            .textInputAutocapitalization(.words)
        Button("Shared.Create") {
            let name = newAlbumName.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            Task {
                do {
                    let newAlbum = try await photosManager.createAlbum(named: name)
                    try await photosManager.moveAlbum(newAlbum, into: folder)
                    newAlbumName = ""
                    fetchContent()
                } catch {
                    debugPrint(error.localizedDescription)
                    ToastManager.shared.showPhotosChangeFailure()
                }
            }
        }
        Button("Shared.Cancel", role: .cancel) {
            newAlbumName = ""
        }
    }
}
