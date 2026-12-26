import CoreSpotlight
import Engine
import SwiftUI
import WidgetKit

struct SpotlightModifier: ViewModifier {

    @AppStorage("AppLockEnabled", store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    var isAppLockEnabled: Bool = false

    func body(content: Content) -> some View {
        content
            .onAppActivation {
                Task { await SpotlightIndexer.shared.scheduleReconcile() }
            }
            .onChange(of: isAppLockEnabled) { _, _ in
                WidgetCenter.shared.reloadAllTimelines()
                Task { await SpotlightIndexer.shared.scheduleReconcile(after: .zero) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .dataActorDidMutateLocally)) { note in
                if let collectionID = note.object as? String {
                    Task { await SpotlightIndexer.shared.scheduleReconcile(libraryIDs: [collectionID]) }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .syncDidApplyRemoteChanges)) { _ in
                Task { await SpotlightIndexer.shared.scheduleReconcile() }
            }
            #if !os(macOS)
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                      let item = SpotlightItemID(identifier) else { return }
                Task {
                    if let destination = await DeepLinkRouter.destination(for: item) {
                        IntentNavigator.shared.open(destination)
                    }
                }
            }
            #endif
    }
}
