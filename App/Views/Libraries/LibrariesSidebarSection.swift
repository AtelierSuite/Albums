#if os(macOS)
import SwiftUI

struct LibrariesSidebarSection: View {

    @EnvironmentObject var libraryManager: LibraryManager
    @EnvironmentObject var navigation: NavigationManager

    @AppStorage("PhotosModeEnabled", store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    var isPhotosModeEnabled: Bool = false

    @Binding var isLibraryManagerPresented: Bool

    var body: some View {
        Section {
            ForEach(libraryManager.libraries) { library in
                row(title: libraryManager.displayName(for: library),
                    systemImage: "square.stack.3d.up",
                    isActive: library.id == libraryManager.currentLibrary.id && !isPhotosModeEnabled) {
                    guard library.id != libraryManager.currentLibrary.id || isPhotosModeEnabled else { return }
                    isPhotosModeEnabled = false
                    libraryManager.switchLibrary(to: library)
                    navigation.signalDataDeleted()
                }
            }
            row(title: String(localized: "PhotosMode", table: "More"),
                systemImage: "photo.on.rectangle",
                isActive: isPhotosModeEnabled) {
                isPhotosModeEnabled = true
            }
        } header: {
            Text("Libraries.Title", tableName: "Libraries")
                .contextMenu {
                    manageButton
                }
        }
    }

    private var manageButton: some View {
        Button(String(localized: "Libraries.Manage", table: "Libraries"), systemImage: "slider.horizontal.3") {
            isLibraryManagerPresented = true
        }
    }

    private func row(title: String, systemImage: String, isActive: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer(minLength: 0.0)
                if isActive {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fontWeight(isActive ? .semibold : .regular)
        .contextMenu {
            manageButton
        }
    }
}
#endif
