import Photos
import SwiftUI

struct RenamePhotosAlbumSheet: View {

    @Environment(\.dismiss) var dismiss
    @Environment(PhotosManager.self) var photosManager

    let collection: PHAssetCollection
    var onRenamed: () -> Void

    @State private var name: String
    @State private var hasFailed: Bool = false

    init(collection: PHAssetCollection, onRenamed: @escaping () -> Void) {
        self.collection = collection
        self.onRenamed = onRenamed
        _name = State(initialValue: collection.localizedTitle ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(collection.localizedTitle ?? "", text: $name)
                        .textInputAutocapitalization(.words)
                }
            }
            .formStyle(.grouped)
            .safeAreaInset(edge: .bottom) {
                Button {
                    rename()
                } label: {
                    Text("Shared.Rename")
                        .bold()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.extraLarge)
                .buttonSizing(.flexible)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                .frame(maxWidth: .infinity)
                .padding(20.0)
            }
            .toolbar {
                ToolbarItem(placement: .sheetLeading) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
            }
            .navigationTitle("ViewTitle.Albums.Rename")
            .navigationBarTitleDisplayMode(.inline)
        }
        .photosChangeFailedAlert(isPresented: $hasFailed)
        .phonePresentationDetents([.medium])
        .macSheetSizing()
        .interactiveDismissDisabled()
    }

    private func rename() {
        Task {
            do {
                try await photosManager.renameAlbum(collection, to: name)
                dismiss()
                onRenamed()
            } catch {
                debugPrint(error.localizedDescription)
                hasFailed = true
            }
        }
    }
}

struct MovePhotosAlbumSheet: View {

    @Environment(\.dismiss) var dismiss

    let collection: PHAssetCollection
    var onMoved: () -> Void

    var body: some View {
        NavigationStack {
            PhotosFolderPickerView(album: collection) {
                dismiss()
                onMoved()
            }
            .toolbar {
                ToolbarItem(placement: .sheetLeading) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
            }
            .navigationTitle(String(localized: "Photos.MoveToFolder", table: "Photos"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .phonePresentationDetents([.medium, .large])
        .macSheetSizing()
    }
}

extension View {
    func photosChangeFailedAlert(isPresented: Binding<Bool>) -> some View {
        alert(String(localized: "Photos.Error.ChangeFailed", table: "Photos"), isPresented: isPresented) {
            Button(role: .close) { }
        }
    }
}

extension ToastManager {
    func showPhotosChangeFailure() {
        showFailure(String(localized: "Photos.Error.ChangeFailed", table: "Photos"))
    }
}
