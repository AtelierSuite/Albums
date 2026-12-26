import os
import WidgetKit

struct PhotoGridEntry: TimelineEntry {
    let date: Date
    let albumID: String?
    let albumName: String?
    let libraryID: String?
    let pics: [PhotostandDatabase.WidgetPic]
    let columns: Int
    let rows: Int
    var isLocked: Bool = false
}

struct PhotoGridProvider: AppIntentTimelineProvider {
    static let log = Logger(subsystem: "com.tsubuzaki.IllustMate.Photostand", category: "Timeline")

    func placeholder(in context: Context) -> PhotoGridEntry {
        let (columns, rows) = gridSize(for: context.family)
        return PhotoGridEntry(date: .now, albumID: nil, albumName: nil, libraryID: nil, pics: [],
                              columns: columns, rows: rows)
    }

    func snapshot(for configuration: SelectAlbumForGridIntent, in context: Context) async -> PhotoGridEntry {
        let (columns, rows) = gridSize(for: context.family)
        let isLocked = PhotostandDatabase.isAppLocked
        guard !isLocked, let album = configuration.album else {
            return PhotoGridEntry(date: .now, albumID: nil, albumName: nil, libraryID: nil, pics: [],
                                  columns: columns, rows: rows, isLocked: isLocked)
        }
        let libraryID = PhotostandDatabase.resolvedLibraryID(
            albumID: album.id, albumLibraryID: album.libraryID, selectedLibraryID: configuration.library?.id
        )
        let pics = autoreleasepool {
            PhotostandDatabase.fetchRandomPics(
                inAlbumWithID: album.id, inLibraryWithID: libraryID, count: columns * rows,
                maxDimension: gridMaxDimension(for: context.family)
            )
        }
        Self.log.notice("PhotoGrid: fetched \(pics.count) image(s) for \(album.id, privacy: .public)")
        return PhotoGridEntry(
            date: .now,
            albumID: album.id,
            albumName: album.name,
            libraryID: libraryID,
            pics: pics,
            columns: columns,
            rows: rows
        )
    }

    func timeline(for configuration: SelectAlbumForGridIntent, in context: Context) async -> Timeline<PhotoGridEntry> {
        let entry = await snapshot(for: configuration, in: context)
        let policy: TimelineReloadPolicy = entry.albumID == nil ? .never : .after(.now.addingTimeInterval(86400))
        return Timeline(entries: [entry], policy: policy)
    }

    private func gridSize(for family: WidgetFamily) -> (columns: Int, rows: Int) {
        switch family {
        case .systemSmall:
            return (2, 2)
        case .systemMedium:
            return (4, 2)
        case .systemLarge:
            return (3, 3)
        @unknown default:
            return (2, 2)
        }
    }

    private func gridMaxDimension(for family: WidgetFamily) -> CGFloat {
        switch family {
        case .systemSmall:
            return 200
        case .systemMedium:
            return 300
        case .systemLarge:
            return 350
        @unknown default:
            return 200
        }
    }
}
