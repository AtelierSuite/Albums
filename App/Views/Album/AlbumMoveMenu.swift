import Engine
import SwiftUI

struct AlbumMoveMenu: View {

    var album: Album
    var totalAlbumCount: Int
    var onMoved: () -> Void
    var onOtherLibraries: () -> Void

    private var rootAlbums: [Album] {
        AlbumHierarchyCache.shared.rootAlbums
    }

    private var lastUsedAlbum: Album? {
        guard let id = LastUsedAlbum.id(in: DataActor.shared.collectionID) else { return nil }
        return AlbumHierarchyCache.shared.album(for: id)
    }

    var body: some View {
        if album.parentAlbumID != nil {
            Button("Shared.MoveOutOfAlbum", systemImage: "tray.and.arrow.up") {
                Task {
                    await DataActor.shared.removeParentAlbum(forAlbumWithidentifier: album.id)
                    onMoved()
                }
            }
        }
        Menu("Shared.MoveTo", systemImage: "tray.and.arrow.down") {
            if let lastUsedAlbum, lastUsedAlbum.id != album.id {
                Section {
                    Button(lastUsedAlbum.name, systemImage: "clock.arrow.circlepath") {
                        move(to: lastUsedAlbum)
                    }
                }
            }
            if !rootAlbums.isEmpty {
                Section {
                    ForEach(rootAlbums) { rootAlbum in
                        AlbumHierarchyMenuItem(
                            targetAlbum: rootAlbum,
                            excludingAlbumID: album.id,
                            excludesDescendants: true
                        ) { destinationAlbum in
                            move(to: destinationAlbum)
                        }
                    }
                }
            }
            Section {
                Button("Shared.MoveToOtherLibrary", systemImage: "square.stack.3d.up") {
                    onOtherLibraries()
                }
            }
        }
    }

    func move(to destinationAlbum: Album) {
        Task {
            await DataActor.shared.addAlbum(withID: album.id,
                                            toAlbumWithID: destinationAlbum.id)
            LastUsedAlbum.set(destinationAlbum.id, in: DataActor.shared.collectionID)
            onMoved()
        }
    }
}

struct AlbumHierarchyMenuItem: View {

    var targetAlbum: Album
    var excludingAlbumID: String
    var excludesDescendants: Bool = false
    var onSelect: (Album) -> Void

    var isExcluded: Bool {
        targetAlbum.id == excludingAlbumID
    }

    var children: [Album] {
        AlbumHierarchyCache.shared.children(of: targetAlbum.id)
    }

    var body: some View {
        if isExcluded && excludesDescendants {
            EmptyView()
        } else if !children.isEmpty {
            Menu(targetAlbum.name) {
                if !isExcluded {
                    Button("Shared.MoveHere", systemImage: "tray.and.arrow.down") {
                        onSelect(targetAlbum)
                    }
                    Divider()
                }
                ForEach(children) { child in
                    AlbumHierarchyMenuItem(
                        targetAlbum: child,
                        excludingAlbumID: excludingAlbumID,
                        excludesDescendants: excludesDescendants,
                        onSelect: onSelect
                    )
                }
            }
        } else if !isExcluded {
            Button(targetAlbum.name) {
                onSelect(targetAlbum)
            }
        }
    }
}
