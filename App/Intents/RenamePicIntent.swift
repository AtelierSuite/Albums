import AppIntents
import Engine

struct RenamePicIntent: AppIntent {
    static let title = LocalizedStringResource("RenamePic.Title", table: "Intents")
    static let description = IntentDescription(LocalizedStringResource("RenamePic.Description", table: "Intents"))
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("Parameter.Pic", table: "Intents"),
               description: LocalizedStringResource("Parameter.RenamePic.Description", table: "Intents"))
    var pic: PicEntity

    @Parameter(title: LocalizedStringResource("Parameter.NewName", table: "Intents"),
               description: LocalizedStringResource("Parameter.NewPicName.Description", table: "Intents"))
    var name: String

    static var parameterSummary: some ParameterSummary {
        Summary("Rename \(\.$pic) to \(\.$name)", table: "Intents")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<PicEntity> & ProvidesDialog {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw IntentError.emptyPicName }
        _ = try await pic.resolvedPic()
        await DataActor.instance(for: pic.libraryID).renamePic(withID: pic.id, to: trimmedName)
        guard let renamed = try await PicEntityQuery().entities(for: [pic.id]).first else {
            throw IntentError.picNotFound
        }
        return .result(
            value: renamed,
            dialog: IntentDialog(LocalizedStringResource("RenamePic.Result.\(trimmedName)", table: "Intents"))
        )
    }
}
