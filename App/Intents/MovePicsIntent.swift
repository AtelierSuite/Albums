import AppIntents
import Engine

struct MovePicsIntent: AppIntent {
    static let title = LocalizedStringResource("MovePics.Title", table: "Intents")
    static let description = IntentDescription(LocalizedStringResource("MovePics.Description", table: "Intents"))
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("Parameter.Pics", table: "Intents"),
               description: LocalizedStringResource("Parameter.Pics.Description", table: "Intents"))
    var pics: [PicEntity]

    @Parameter(title: LocalizedStringResource("Parameter.DestinationAlbum", table: "Intents"),
               description: LocalizedStringResource("Parameter.DestinationAlbum.Description", table: "Intents"))
    var album: AlbumEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Move \(\.$pics) to \(\.$album)", table: "Intents")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[PicEntity]> & ProvidesDialog {
        try AppLock.ensureUnlocked()
        let destination = try await album.resolvedAlbum()
        let dataActor = DataActor.instance(for: album.libraryID)
        guard pics.allSatisfy({ $0.libraryID == album.libraryID }) else { throw IntentError.picsInOtherLibrary }
        let existingIDs = try await dataActor.pics(withIDs: pics.map(\.id)).map(\.id)
        guard !existingIDs.isEmpty else { throw IntentError.picNotFound }
        await dataActor.addPics(withIDs: existingIDs, toAlbumWithID: album.id)
        let moved = try await PicEntityQuery().entities(for: existingIDs)
        return .result(
            value: moved,
            dialog: IntentDialog(LocalizedStringResource("MovePics.Result.\(moved.count)-\(destination.name)",
                                                         table: "Intents"))
        )
    }
}
