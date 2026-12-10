import AppIntents
import Engine

struct ListAlbumsIntent: AppIntent {
    static let title = LocalizedStringResource("ListAlbums.Title", table: "Intents")
    static let description = IntentDescription(LocalizedStringResource("ListAlbums.Description", table: "Intents"))
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("Parameter.Library", table: "Intents"),
               description: LocalizedStringResource("Parameter.ListAlbumsLibrary.Description", table: "Intents"))
    var library: LibraryEntity?

    static var parameterSummary: some ParameterSummary {
        When(\.$library, .hasAnyValue) {
            Summary("List albums in \(\.$library)", table: "Intents")
        } otherwise: {
            Summary("List albums", table: "Intents") {
                \.$library
            }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[AlbumEntity]> {
        try AppLock.ensureUnlocked()
        if let library, await LibrariesActor.shared.library(for: library.id) == nil {
            throw IntentError.libraryNotFound
        }
        let albums = try await AlbumEntityQuery().suggestedEntities()
        guard let library else { return .result(value: albums) }
        return .result(value: albums.filter { $0.libraryID == library.id })
    }
}
