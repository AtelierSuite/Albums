import Engine
import SwiftUI

struct PicCarouselStrip: View {

    @Environment(ViewerManager.self) var viewer

    var axis: Axis = .horizontal

    var body: some View {
        ViewerCarouselStrip(axis: axis, items: viewer.allPics, itemID: \.id,
                            currentIndex: viewer.currentIndex, displayedID: viewer.displayedPic?.id) { index in
            viewer.navigateTo(index: index)
        } thumbnail: { pic, isSelected in
            CarouselThumbnail(pic: pic, isSelected: isSelected)
        }
    }
}
