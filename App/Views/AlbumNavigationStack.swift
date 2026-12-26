import Engine
import SwiftUI

struct AlbumNavigationStack: View {

    var album: Album
    @State var viewPath: [ViewPath] = []

    var body: some View {
        ZStack {
            NavigationStack(path: $viewPath) {
                AlbumView(currentAlbum: album)
                    .navigationDestination(for: ViewPath.self) { viewPath in
                        Group {
                            if case .album(let album) = viewPath {
                                AlbumView(currentAlbum: album)
                            } else {
                                Color.clear
                            }
                        }
                        .macBackButton()
                    }
            }
            .macSwipeBackContainer(depth: viewPath.count)
        }
        .id(album.id)
    }
}
