import SwiftUI
import UniformTypeIdentifiers

struct FileImportModifier: ViewModifier {
    @Binding var isFileImporterPresented: Bool
    var onFilesImported: ([URL]) -> Void

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $isFileImporterPresented,
                allowedContentTypes: [.image, .movie],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    onFilesImported(urls)
                }
            }
    }
}

