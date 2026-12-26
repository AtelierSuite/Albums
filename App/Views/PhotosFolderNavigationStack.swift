import Photos
import SwiftUI

struct PhotosFolderNavigationStack: View {

    var wrapper: PHObjectWrapper<PHCollectionList>
    @State var viewPath: [ViewPath] = []

    var body: some View {
        NavigationStack(path: $viewPath) {
            PhotosFolderView(folder: wrapper.object)
                .navigationDestination(for: ViewPath.self) { viewPath in
                    Group {
                        switch viewPath {
                        case .photosFolder(let innerWrapper):
                            PhotosFolderView(folder: innerWrapper.object)
                        case .photosAlbum(let innerWrapper):
                            PhotosAlbumContentView(collection: innerWrapper.object)
                        default: Color.clear
                        }
                    }
                    .macBackButton()
                }
        }
        .macSwipeBackContainer(depth: viewPath.count)
    }
}
