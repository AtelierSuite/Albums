#if DEBUG
import Engine
import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum ScreenshotSeeder {

    private struct Manifest: Decodable {
        let libraries: [Library]
        let titles: [String: String]?
    }

    private struct Library: Decodable {
        let `default`: Bool?
        let name: String?
        let cover: [String]?
        let albums: [Album]
        let pics: [String]
    }

    private struct Album: Decodable {
        let name: String
        let pics: [String]
        let albums: [Album]?
    }

    private struct Seeding {
        let seedURL: URL
        let titles: [String: String]
        var dateAdded = Date(timeIntervalSince1970: 1_791_100_000)

        func title(for name: String) -> String {
            let parts = name.split(separator: "~").map(String.init)
            let title = titles[parts[0]] ?? parts[0]
            return parts.count > 1 ? "\(title) 2" : title
        }

        mutating func seed(_ library: Library) async {
            let libraryID: String
            if library.default == true {
                libraryID = PicLibrary.defaultID
            } else {
                libraryID = await LibrariesActor.shared.createLibrary(name: library.name ?? "").id
            }
            let dataActor = DataActor.instance(for: libraryID)
            if await dataActor.isLibraryV2MigrationComplete() {
                await LibrariesActor.shared.setLibraryMigrated(true, forID: libraryID)
            }
            for album in library.albums {
                await seed(album, parentID: nil, into: dataActor)
            }
            for pic in library.pics {
                await addPic(pic, albumID: nil, into: dataActor)
            }
            if let cover = library.cover {
                let pics = (try? await dataActor.allPicSkeletons()) ?? []
                let coverIDs = cover.compactMap { name in pics.first { $0.name == title(for: name) }?.id }
                await LibrariesActor.shared.setCoverPicIDs(coverIDs, forID: libraryID)
            }
        }

        private mutating func seed(_ album: Album, parentID: String?, into dataActor: DataActor) async {
            let created = await dataActor.createAlbum(album.name, parentAlbumID: parentID)
            for child in album.albums ?? [] {
                await seed(child, parentID: created.id, into: dataActor)
            }
            for pic in album.pics {
                await addPic(pic, albumID: created.id, into: dataActor)
            }
        }

        private mutating func addPic(_ name: String, albumID: String?, into dataActor: DataActor) async {
            guard let data = try? Data(contentsOf: seedURL.appendingPathComponent("\(name).jpg")) else { return }
            await dataActor.createPic(title(for: name), data: data, inAlbumWithID: albumID, dateAdded: dateAdded)
            dateAdded = dateAdded.addingTimeInterval(-3_600)
        }
    }

    static var isActive: Bool {
        #if ATELIER_SCREENSHOTS && (targetEnvironment(simulator) || os(macOS))
        Bundle.main.object(forInfoDictionaryKey: "AtelierScreenshotBuild") as? Bool == true &&
            UserDefaults.standard.bool(forKey: "ScreenshotMode")
        #else
        false
        #endif
    }

    static var albumToOpen: String? {
        UserDefaults.standard.string(forKey: "ScreenshotOpenAlbum")
    }

    static var picToOpen: String? {
        UserDefaults.standard.string(forKey: "ScreenshotOpenPic")
    }

    static var selectsPics: Bool {
        UserDefaults.standard.bool(forKey: "ScreenshotSelection")
    }

    static var findsDuplicates: Bool {
        UserDefaults.standard.bool(forKey: "ScreenshotFindDuplicates")
    }

    @MainActor static var canOpenTargets = false
    @MainActor static var didOpenTargets = false

    @MainActor
    static func openRequestedAlbum(in navigation: NavigationManager) async {
        defer { canOpenTargets = true }
        guard let name = albumToOpen,
              let albums = try? await DataActor.shared.albumsWithCounts(in: nil, sortedBy: .nameAscending),
              let album = albums.first(where: { $0.name == name }) else { return }
        if UIDevice.current.userInterfaceIdiom == .phone {
            navigation.collectionTabPath = [.library(id: PicLibrary.defaultID), .album(album: album)]
        } else {
            navigation.collectionTabPath = [.album(album: album)]
        }
    }

    @MainActor
    static func resetNavigation() {
        let defaults = UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate")
        defaults?.set(PicLibrary.defaultID, forKey: "CurrentCollectionID")
        defaults?.set(false, forKey: "PhotosModeEnabled")
        defaults?.removeObject(forKey: "LastLibraryLocation")
        defaults?.removeObject(forKey: "LastAlbumID")
    }

    static func applyAlbumStyle() async {
        let style = UserDefaults.standard.string(forKey: "ScreenshotAlbumStyle")
            ?? AlbumPreferences.defaults.albumViewStyle
        let dataActor = DataActor.instance(for: PicLibrary.defaultID)
        var preferences = await dataActor.preferences(forAlbumWithID: "__root__")
        preferences.albumID = "__root__"
        preferences.albumViewStyle = style
        let columnCount = UserDefaults.standard.integer(forKey: "ScreenshotAlbumColumnCount")
        preferences.albumColumnCount = columnCount > 0 ? columnCount : AlbumPreferences.defaults.albumColumnCount
        await dataActor.savePreferences(preferences)
    }

    static func seedIfNeeded() async {
        guard isActive else { return }
        #if os(macOS) && ATELIER_SCREENSHOTS
        let base = PicLibrary.screenshotFolder
        #else
        let base = URL.cachesDirectory
        #endif
        let seedURL = base.appending(path: "ScreenshotSeed")
        let marker = PicLibrary.databaseURL(fileName: "Samples.ready", collectionID: PicLibrary.defaultID)
        guard !FileManager.default.fileExists(atPath: marker.path()),
              let data = try? Data(contentsOf: seedURL.appending(path: "manifest.json")),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return }
        var seeding = Seeding(seedURL: seedURL, titles: manifest.titles ?? [:])
        for library in manifest.libraries {
            await seeding.seed(library)
        }
        try? Data().write(to: marker, options: .atomic)
    }

    @MainActor
    static func load(_ libraries: LibraryManager, navigation: NavigationManager) async {
        guard isActive else { return }
        resetNavigation()
        await seedIfNeeded()
        await applyAlbumStyle()
        await libraries.loadLibraries()
        await openRequestedAlbum(in: navigation)
        navigation.signalDataChanged()
    }
}
#endif
