import Photos
import SwiftUI

struct PhotosFolderNavigationStack: View {

    var wrapper: PHCollectionListWrapper
    @State var viewPath: [ViewPath] = []

    var body: some View {
        NavigationStack(path: $viewPath) {
            PhotosFolderView(folder: wrapper.collectionList)
                .navigationDestination(for: ViewPath.self) { viewPath in
                    Group {
                        switch viewPath {
                        case .photosFolder(let innerWrapper):
                            PhotosFolderView(folder: innerWrapper.collectionList)
                        case .photosAlbum(let innerWrapper):
                            PhotosAlbumContentView(collection: innerWrapper.collection)
                        default: Color.clear
                        }
                    }
                    .macBackButton()
                }
        }
        .macSwipeBackContainer(depth: viewPath.count)
    }
}
