#if os(macOS)
import Engine
import SwiftUI

struct LibrariesSidebarSection: View {

    @EnvironmentObject var libraryManager: LibraryManager
    @EnvironmentObject var navigation: NavigationManager

    @AppStorage("PhotosModeEnabled", store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    var isPhotosModeEnabled: Bool = false
    @AppStorage("MacSidebarLibrariesExpanded")
    private var isExpanded: Bool = true

    @Binding var isCreatingLibrary: Bool
    @Binding var libraryToEdit: PicLibrary?
    @Binding var isEditingPhotos: Bool

    var body: some View {
        Section(isExpanded: $isExpanded) {
            ForEach(groupedLibraries) { library in
                row(title: libraryManager.displayName(for: library),
                    systemImage: "square.stack.3d.up",
                    isSynced: library.syncEnabled,
                    isActive: library.id == libraryManager.currentLibrary.id && !isPhotosModeEnabled) {
                    guard library.id != libraryManager.currentLibrary.id || isPhotosModeEnabled else { return }
                    isPhotosModeEnabled = false
                    libraryManager.switchLibrary(to: library)
                    navigation.signalDataDeleted()
                }
                .contextMenu {
                    Button(String(localized: "Libraries.Edit.Title", table: "Libraries"), systemImage: "pencil") {
                        libraryToEdit = library
                    }
                }
            }
            row(title: String(localized: "PhotosMode", table: "More"),
                systemImage: "photo.on.rectangle",
                isActive: isPhotosModeEnabled) {
                isPhotosModeEnabled = true
            }
            .contextMenu {
                Button(String(localized: "Libraries.Edit.Title", table: "Libraries"), systemImage: "pencil") {
                    isEditingPhotos = true
                }
            }
        } header: {
            HStack {
                Text("Libraries.Title", tableName: "Libraries")
                Spacer(minLength: 0.0)
                Button {
                    isCreatingLibrary = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help(String(localized: "Libraries.New", table: "Libraries"))
                .accessibilityLabel(Text("Libraries.New", tableName: "Libraries"))
            }
            .padding(.trailing, 14.0)
        }
    }

    private var groupedLibraries: [PicLibrary] {
        libraryManager.libraries.filter { !$0.syncEnabled } + libraryManager.libraries.filter(\.syncEnabled)
    }

    private func row(title: String, systemImage: String, isSynced: Bool = false, isActive: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                if isSynced {
                    Image(systemName: "icloud")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Sync.Title", tableName: "More"))
                }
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
    }
}
struct LibrariesSidebarPresentations: ViewModifier {

    @EnvironmentObject var libraryManager: LibraryManager
    @EnvironmentObject var navigation: NavigationManager
    @Environment(ConcurrencyManager.self) var concurrency
    @Environment(ImageMigrationManager.self) var imageMigration

    @Binding var isCreatingLibrary: Bool
    @Binding var libraryToEdit: PicLibrary?
    @Binding var isEditingPhotos: Bool

    @State private var newLibraryName: String = ""

    func body(content: Content) -> some View {
        content
            .alert(String(localized: "Libraries.New", table: "Libraries"), isPresented: $isCreatingLibrary) {
                TextField(String(localized: "Libraries.New.Placeholder", table: "Libraries"),
                          text: $newLibraryName)
                Button(String(localized: "Shared.Create", table: "Libraries")) {
                    let trimmed = newLibraryName.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty else { return }
                    Task {
                        _ = await libraryManager.createLibrary(name: trimmed)
                    }
                }
                Button("Shared.Cancel", role: .cancel) { }
            }
            .onChange(of: isCreatingLibrary) { _, isCreating in
                if isCreating {
                    newLibraryName = ""
                }
            }
            .sheet(item: $libraryToEdit) { library in
                EditLibrarySheet(library: library, dismissAll: {
                    libraryToEdit = nil
                })
                .environmentObject(libraryManager)
                .environmentObject(navigation)
                .environment(concurrency)
                .environment(imageMigration)
                .macSheetSizing()
            }
            .sheet(isPresented: $isEditingPhotos) {
                PhotosLibrarySheet(dismissAll: {
                    isEditingPhotos = false
                })
                .macSheetSizing()
            }
    }
}
#endif
