import Engine
import Photos
import SwiftUI

// MARK: - Sheets

extension PhotosCollectionView {
    @ViewBuilder
    var photosNewAlbumAlert: some View {
        TextField(String(localized: "Albums.Create.Placeholder", table: "Albums"), text: $newAlbumName)
            .textInputAutocapitalization(.words)
        Button("Shared.Create") {
            let name = newAlbumName.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            Task {
                do {
                    _ = try await photosManager.createAlbum(named: name)
                    newAlbumName = ""
                    refreshCollections()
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
