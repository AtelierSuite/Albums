import AppIntents
import Engine

struct OpenPicIntent: OpenIntent {
    static let title = LocalizedStringResource("OpenPic.Title", table: "Intents")
    static let description = IntentDescription(LocalizedStringResource("OpenPic.Description", table: "Intents"))
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: LocalizedStringResource("Parameter.Pic", table: "Intents"),
               description: LocalizedStringResource("Parameter.OpenPic.Description", table: "Intents"))
    var target: PicEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$target)", table: "Intents")
    }

    init() {}

    init(target: PicEntity) {
        self.target = target
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let pic = try await target.resolvedPic()
        IntentNavigator.shared.open(.pic(id: pic.id, albumID: pic.containingAlbumID, libraryID: target.libraryID))
        return .result()
    }
}
