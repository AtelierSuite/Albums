import Engine
import SwiftUI

struct ContentCredentialsModifier: ViewModifier {

    func body(content: Content) -> some View {
        content
            .task {
                await ContentCredentialsScanner.shared.scheduleScan(after: .seconds(3))
            }
            .onAppActivation {
                Task { await ContentCredentialsScanner.shared.scheduleScan(after: .seconds(3)) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .dataActorDidMutateLocally)) { note in
                if let collectionID = note.object as? String {
                    Task { await ContentCredentialsScanner.shared.scheduleScan(libraryIDs: [collectionID]) }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .syncDidApplyRemoteChanges)) { _ in
                Task { await ContentCredentialsScanner.shared.scheduleScan() }
            }
    }
}
