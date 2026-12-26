import Engine
import SwiftUI

struct CarouselThumbnail: View {

    let pic: Pic
    let isSelected: Bool

    @State private var thumbnail: PlatformImage?

    var body: some View {
        ViewerCarouselThumbnailFrame(image: thumbnail, isSelected: isSelected)
            .task(id: pic.identifiableString()) {
                let prepared = await ThumbnailCache.shared.thumbnail(for: pic)
                guard !Task.isCancelled, let prepared else { return }
                thumbnail = prepared
            }
            .onReceive(NotificationCenter.default.publisher(for: .picThumbnailDidChange)) { notification in
                guard notification.object as? String == pic.id,
                      let cached = ThumbnailCache.shared.image(forKey: pic.id) else { return }
                thumbnail = cached
            }
    }
}
