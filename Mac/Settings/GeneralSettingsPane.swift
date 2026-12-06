import Engine
import SwiftUI

struct GeneralSettingsPane: View {

    @Environment(AuthenticationManager.self) private var auth

    @AppStorage("AppLockEnabled", store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var isAppLockEnabled: Bool = false
    @AppStorage(viewerFitToScreenKey, store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var fitToScreen: Bool = false
    @AppStorage(viewerBackgroundTypeKey, store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var viewerBackgroundType: ViewerBackgroundType = .immersive
    @AppStorage(viewerShowResolutionKey, store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var showResolutionByDefault: Bool = true
    @AppStorage(importShowNotificationKey, store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var showImportNotification: Bool = true
    @AppStorage("ShareSheetOpenSearch", store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var openSearchWhenSharing: Bool = false
    @AppStorage("ShareSheetShowAnimation", store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var showAnimationWhenSaving: Bool = false
    @AppStorage("ShareSheetQuickImport", store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var quickImport: Bool = false
    @AppStorage("ShareSheetDefaultAlbum", store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var defaultAlbumID: String = ""

    @State private var allAlbums: [Album] = []

    private var shareSheetNote: String {
        guard quickImport, !defaultAlbumID.isEmpty else {
            return String(localized: "ShareSheet.QuickImport.Description", table: "More")
        }
        return defaultAlbumID == "__collection__"
            ? String(localized: "ShareSheet.DefaultAlbum.Collection.Description", table: "More")
            : String(localized: "ShareSheet.DefaultAlbum.Description", table: "More")
    }

    var body: some View {
        SettingsForm {
            SettingsRow(String(localized: "Security", table: "More")) {
                VStack(alignment: .leading, spacing: 6.0) {
                    Toggle(String(localized: "AppLock", table: "More"), isOn: $isAppLockEnabled)
                        .disabled(!auth.canAuthenticate)
                    SettingsNote(text: String(localized: "AppLock.Description", table: "More"))
                }
            }
            SettingsRow(String(localized: "Viewer", table: "More")) {
                VStack(alignment: .leading, spacing: 6.0) {
                    Toggle(String(localized: "Viewer.FitToScreen", table: "More"), isOn: $fitToScreen)
                    Toggle(String(localized: "Viewer.ShowResolution", table: "More"),
                           isOn: $showResolutionByDefault)
                }
            }
            SettingsRow(String(localized: "Viewer.BackgroundType", table: "More")) {
                Picker(String(localized: "Viewer.BackgroundType", table: "More"),
                       selection: $viewerBackgroundType) {
                    Text("Viewer.BackgroundType.Immersive", tableName: "More")
                        .tag(ViewerBackgroundType.immersive)
                    Text("Viewer.BackgroundType.FollowSystem", tableName: "More")
                        .tag(ViewerBackgroundType.followSystem)
                    Text("Viewer.BackgroundType.Dark", tableName: "More")
                        .tag(ViewerBackgroundType.dark)
                }
                .labelsHidden()
                .fixedSize()
            }
            SettingsRow(String(localized: "ShareSheet", table: "More")) {
                VStack(alignment: .leading, spacing: 6.0) {
                    Toggle(String(localized: "ShareSheet.OpenSearch", table: "More"), isOn: $openSearchWhenSharing)
                    Toggle(String(localized: "ShareSheet.ShowAnimation", table: "More"),
                           isOn: $showAnimationWhenSaving)
                    Toggle(String(localized: "ShareSheet.QuickImport", table: "More"), isOn: $quickImport)
                    if quickImport {
                        Picker(String(localized: "ShareSheet.DefaultAlbum", table: "More"),
                               selection: $defaultAlbumID) {
                            Text("ShareSheet.DefaultAlbum.None", tableName: "More")
                                .tag("")
                            Divider()
                            Text("ShareSheet.DefaultAlbum.Collection", tableName: "More")
                                .tag("__collection__")
                            Divider()
                            ForEach(allAlbums) { album in
                                Text(album.name).tag(album.id)
                            }
                        }
                        .fixedSize()
                    }
                    SettingsNote(text: shareSheetNote)
                }
            }
            SettingsRow(String(localized: "Import", table: "More")) {
                VStack(alignment: .leading, spacing: 6.0) {
                    Toggle(String(localized: "Import.ShowNotification", table: "More"),
                           isOn: $showImportNotification)
                    SettingsNote(text: String(localized: "Import.ShowNotification.Description", table: "More"))
                }
            }
        }
        .task {
            allAlbums = (try? await DataActor.shared.albumsWithCounts(sortedBy: .nameAscending)) ?? []
        }
        .onReceive(NotificationCenter.default.publisher(for: .dataActorDidMutateLocally)) { _ in
            Task {
                allAlbums = (try? await DataActor.shared.albumsWithCounts(sortedBy: .nameAscending)) ?? []
            }
        }
    }
}
