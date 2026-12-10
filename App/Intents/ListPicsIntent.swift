import AppIntents
import Engine

struct ListPicsIntent: AppIntent {
    static let title = LocalizedStringResource("ListPics.Title", table: "Intents")
    static let description = IntentDescription(
        LocalizedStringResource("ListPics.Description", table: "Intents"),
        searchKeywords: [
            LocalizedStringResource("ListPics.Keyword.Unsorted", table: "Intents"),
            LocalizedStringResource("ListPics.Keyword.Inbox", table: "Intents")
        ]
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("Parameter.SourceAlbum", table: "Intents"),
               description: LocalizedStringResource("Parameter.SourceAlbum.Description", table: "Intents"))
    var album: AlbumEntity?

    @Parameter(title: LocalizedStringResource("Parameter.Library", table: "Intents"),
               description: LocalizedStringResource("Parameter.Library.Description", table: "Intents"))
    var library: LibraryEntity?

    @Parameter(title: LocalizedStringResource("Parameter.Limit", table: "Intents"),
               description: LocalizedStringResource("Parameter.Limit.Description", table: "Intents"),
               default: 50, inclusiveRange: (1, 500))
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        When(\.$album, .hasAnyValue) {
            Summary("List pics in \(\.$album)", table: "Intents") {
                \.$limit
            }
        } otherwise: {
            Summary("List pics not in an album in \(\.$library)", table: "Intents") {
                \.$album
                \.$limit
            }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[PicEntity]> {
        try AppLock.ensureUnlocked()
        let libraryID: String
        let model: Album?
        if let album {
            model = try await album.resolvedAlbum()
            libraryID = album.libraryID
        } else {
            model = nil
            libraryID = library?.id ?? PicLibrary.persistedCurrentID
            guard await LibrariesActor.shared.library(for: libraryID) != nil else {
                throw IntentError.libraryNotFound
            }
        }
        let libraries = await LibrariesActor.shared.allLibraries()
        let libraryName = libraries.first { $0.id == libraryID }
            .flatMap { PicEntity.libraryName(for: $0, among: libraries.count) }
        let dataActor = DataActor.instance(for: libraryID)
        let skeletons = try await dataActor.picSkeletons(in: model, order: .reverse, limit: limit, offset: 0)
        let pics = try await dataActor.pics(withIDs: skeletons.map(\.id))
        guard !pics.isEmpty else { throw IntentError.noPics }
        return .result(value: pics.map { PicEntity(pic: $0, libraryID: libraryID, albumName: model?.name, libraryName: libraryName) })
    }
}
