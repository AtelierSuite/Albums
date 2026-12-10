import AppIntents
import CoreSpotlight
import CoreTransferable
import Engine
import UniformTypeIdentifiers

struct PicEntity: IndexedEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: LocalizedStringResource("Entity.Pic", table: "Intents"))
    }

    static let defaultQuery = PicEntityQuery()

    let id: String
    let libraryID: String
    let albumID: String?
    let isVideo: Bool
    let thumbnailData: Data?
    let libraryName: String?

    @Property(title: LocalizedStringResource("Property.PicName", table: "Intents"), indexingKey: \.displayName)
    var name: String

    @Property(title: LocalizedStringResource("Property.ContainingAlbum", table: "Intents"))
    var albumName: String?

    @Property(title: LocalizedStringResource("Property.DateAdded", table: "Intents"))
    var dateAdded: Date

    @Property(title: LocalizedStringResource("Property.PinnedInAlbum", table: "Intents"))
    var isPinned: Bool

    init(id: String, libraryID: String, name: String, albumID: String?, albumName: String?,
         isVideo: Bool, dateAdded: Date, isPinned: Bool, thumbnailData: Data? = nil, libraryName: String? = nil) {
        self.id = id
        self.libraryID = libraryID
        self.albumID = albumID
        self.isVideo = isVideo
        self.thumbnailData = thumbnailData
        self.libraryName = libraryName
        self.name = name
        self.albumName = albumName
        self.dateAdded = dateAdded
        self.isPinned = isPinned
    }

    init(pic: Pic, libraryID: String, albumName: String?, libraryName: String? = nil) {
        self.init(id: pic.id, libraryID: libraryID, name: pic.name,
                  albumID: pic.containingAlbumID, albumName: albumName,
                  isVideo: pic.isVideo, dateAdded: pic.dateAdded, isPinned: pic.isPinned,
                  thumbnailData: pic.thumbnailData, libraryName: libraryName)
    }

    static func libraryName(for library: PicLibrary, among libraryCount: Int) -> String? {
        libraryCount > 1 ? LibraryEntity.displayName(for: library.name) : nil
    }

    var displayRepresentation: DisplayRepresentation {
        let image = thumbnailData.map { DisplayRepresentation.Image(data: $0) }
        let subtitle = [albumName, libraryName].compactMap { $0 }.joined(separator: " · ")
        if subtitle.isEmpty {
            return DisplayRepresentation(title: "\(name)", image: image)
        }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(subtitle)", image: image)
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.contentDescription = albumName
        attributes.addedDate = dateAdded
        attributes.contentType = isVideo ? UTType.movie.identifier : UTType.image.identifier
        attributes.thumbnailData = thumbnailData
        return attributes
    }

    func resolvedPic() async throws -> Pic {
        try AppLock.ensureUnlocked()
        guard await LibrariesActor.shared.library(for: libraryID) != nil else {
            throw IntentError.libraryNotFound
        }
        guard let pic = try await DataActor.instance(for: libraryID).pics(withIDs: [id]).first else {
            throw IntentError.picNotFound
        }
        return pic
    }

    func intentFile() async throws -> IntentFile {
        if isVideo {
            guard let url = await PicOriginalExporter.videoFileURL(forPicID: id, name: name, in: libraryID) else {
                throw IntentError.picNotFound
            }
            return IntentFile(fileURL: url, filename: url.lastPathComponent, type: UTType(filenameExtension: url.pathExtension))
        }
        guard let data = await PicOriginalExporter.imageData(forPicID: id, in: libraryID) else {
            throw IntentError.picNotFound
        }
        let fileExtension = PicOriginalExporter.imageFileExtension(for: data)
        return IntentFile(data: data,
                          filename: "\(PicOriginalExporter.filenameStem(from: name)).\(fileExtension)",
                          type: UTType(filenameExtension: fileExtension))
    }
}

extension PicEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .image) { entity in
            _ = try await entity.resolvedPic()
            guard let url = await PicOriginalExporter.imageFileURL(forPicID: entity.id, name: entity.name,
                                                                   in: entity.libraryID) else {
                throw PicExportError.unavailable
            }
            return SentTransferredFile(url)
        }
        .exportingCondition { !$0.isVideo }
        FileRepresentation(exportedContentType: .movie) { entity in
            _ = try await entity.resolvedPic()
            guard let url = await PicOriginalExporter.videoFileURL(forPicID: entity.id, name: entity.name,
                                                                   in: entity.libraryID) else {
                throw PicExportError.unavailable
            }
            return SentTransferredFile(url)
        }
        .exportingCondition { $0.isVideo }
    }
}

extension AlbumEntity: IndexedEntity {}

struct PicEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [PicEntity] {
        try AppLock.ensureUnlocked()
        let libraries = await LibraryEntity.orderedLibraries()
        var remaining = Set(identifiers)
        var found: [String: PicEntity] = [:]
        for library in libraries where !remaining.isEmpty {
            let dataActor = DataActor.instance(for: library.id)
            let pics = (try? await dataActor.pics(withIDs: Array(remaining))) ?? []
            for pic in pics where pic.dateDeleted == nil {
                var albumName: String?
                if let albumID = pic.containingAlbumID {
                    albumName = await dataActor.album(for: albumID)?.name
                }
                found[pic.id] = PicEntity(pic: pic, libraryID: library.id, albumName: albumName,
                                          libraryName: PicEntity.libraryName(for: library, among: libraries.count))
                remaining.remove(pic.id)
            }
        }
        return identifiers.compactMap { found[$0] }
    }

    func entities(matching string: String) async throws -> [PicEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        try AppLock.ensureUnlocked()
        guard !query.isEmpty else { return [] }
        var entities: [PicEntity] = []
        let libraries = await LibraryEntity.orderedLibraries()
        for library in libraries {
            let dataActor = DataActor.instance(for: library.id)
            guard let results = try? await dataActor.searchLibrary(matching: query, albumLimit: 1, picLimit: 50),
                  let pics = try? await dataActor.pics(withIDs: results.pics.map(\.id)) else { continue }
            entities += pics.map { pic in
                PicEntity(pic: pic, libraryID: library.id,
                          albumName: pic.containingAlbumID.flatMap { results.albumNames[$0] },
                          libraryName: PicEntity.libraryName(for: library, among: libraries.count))
            }
        }
        return entities
    }
}
