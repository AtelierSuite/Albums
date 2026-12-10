import AppIntents

struct AlbumEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: LocalizedStringResource("Entity.Album", table: "Intents"))
    }

    let id: String
    let libraryID: String

    @Property(title: LocalizedStringResource("Property.AlbumName", table: "Intents"))
    var name: String

    @Property(title: LocalizedStringResource("Property.AlbumLibrary", table: "Intents"))
    var libraryName: String?

    init(id: String, libraryID: String, name: String, libraryName: String? = nil) {
        self.id = id
        self.libraryID = libraryID
        self.name = name
        self.libraryName = libraryName
    }

    var displayRepresentation: DisplayRepresentation {
        if let libraryName {
            DisplayRepresentation(title: "\(name)", subtitle: "\(libraryName)")
        } else {
            DisplayRepresentation(title: "\(name)")
        }
    }
}
