import AppIntents
import Engine

struct PinPicsIntent: AppIntent {
    static let title = LocalizedStringResource("PinPics.Title", table: "Intents")
    static let description = IntentDescription(LocalizedStringResource("PinPics.Description", table: "Intents"))
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("Parameter.Pics", table: "Intents"),
               description: LocalizedStringResource("Parameter.Pics.Description", table: "Intents"))
    var pics: [PicEntity]

    @Parameter(title: LocalizedStringResource("Parameter.Pinned", table: "Intents"),
               description: LocalizedStringResource("Parameter.Pinned.Description", table: "Intents"),
               default: true)
    var pinned: Bool

    static var parameterSummary: some ParameterSummary {
        When(\.$pinned, .equalTo, true) {
            Summary("Pin \(\.$pics)", table: "Intents") {
                \.$pinned
            }
        } otherwise: {
            Summary("Unpin \(\.$pics)", table: "Intents") {
                \.$pinned
            }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[PicEntity]> & ProvidesDialog {
        try AppLock.ensureUnlocked()
        var updatedIDs: [String] = []
        var changedCount = 0
        for (libraryID, entities) in Dictionary(grouping: pics, by: \.libraryID) {
            guard await LibrariesActor.shared.library(for: libraryID) != nil else { continue }
            let dataActor = DataActor.instance(for: libraryID)
            let existing = try await dataActor.pics(withIDs: entities.map(\.id))
            changedCount += existing.filter { $0.isPinned != pinned }.count
            await dataActor.setPinned(pinned, forPicsWithIDs: existing.map(\.id))
            updatedIDs += existing.map(\.id)
        }
        guard !updatedIDs.isEmpty else { throw IntentError.picNotFound }
        let updated = try await PicEntityQuery().entities(for: updatedIDs)
        let dialog = pinned
            ? LocalizedStringResource("PinPics.Result.Pinned.\(changedCount)", table: "Intents")
            : LocalizedStringResource("PinPics.Result.Unpinned.\(changedCount)", table: "Intents")
        return .result(value: updated, dialog: IntentDialog(dialog))
    }
}
