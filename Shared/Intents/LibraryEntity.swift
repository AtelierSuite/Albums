import AppIntents

struct LibraryEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: LocalizedStringResource("Entity.Library", table: "Intents"))
    }

    let id: String

    @Property(title: LocalizedStringResource("Property.LibraryName", table: "Intents"))
    var name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    static func displayName(for name: String) -> String {
        name.isEmpty ? String(localized: "Library.Default", table: "Intents") : name
    }
}
