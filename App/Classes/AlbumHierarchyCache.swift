import Engine
import Foundation

@MainActor @Observable
final class AlbumHierarchyCache {
    static let shared = AlbumHierarchyCache()

    private(set) var rootAlbums: [Album] = []
    private(set) var childrenByParentID: [String: [Album]] = [:]
    private(set) var albumsByID: [String: Album] = [:]

    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(forName: .dataActorDidMutateLocally, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.reload()
                }
            }
        )
        observers.append(
            center.addObserver(forName: .syncDidApplyRemoteChanges, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.reload()
                }
            }
        )
    }

    func children(of albumID: String) -> [Album] {
        childrenByParentID[albumID] ?? []
    }

    func album(for id: String) -> Album? {
        albumsByID[id]
    }

    func reload() {
        reloadTask?.cancel()
        let actor = DataActor.shared
        let expectedCollectionID = actor.collectionID
        reloadTask = Task {
            let all = (try? await actor.allAlbumSkeletons(sortedBy: .nameAscending)) ?? []
            guard !Task.isCancelled, DataActor.shared.collectionID == expectedCollectionID else { return }
            var roots: [Album] = []
            var children: [String: [Album]] = [:]
            var byID: [String: Album] = [:]
            for album in all {
                byID[album.id] = album
                if let parentID = album.parentAlbumID {
                    children[parentID, default: []].append(album)
                } else {
                    roots.append(album)
                }
            }
            rootAlbums = roots
            childrenByParentID = children
            albumsByID = byID
        }
    }
}
