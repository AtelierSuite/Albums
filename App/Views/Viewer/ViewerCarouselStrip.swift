import Engine
import SwiftUI

struct ViewerCarouselStrip<Item, Thumbnail: View>: View {

    let axis: Axis
    let items: [Item]
    let itemID: KeyPath<Item, String>
    let currentIndex: Int
    let displayedID: String?
    let onSelect: (Int) -> Void
    @ViewBuilder let thumbnail: (Item, Bool) -> Thumbnail

    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if axis == .horizontal {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 4.0) {
                            buttons
                        }
                        .padding(.horizontal, 20.0)
                    }
                    .frame(height: 56.0)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 4.0) {
                            buttons
                        }
                        .padding(.vertical, 8.0)
                    }
                    .frame(width: 56.0)
                }
            }
            .onChange(of: currentIndex) { _, _ in
                if let displayedID {
                    withAnimation(.smooth) {
                        proxy.scrollTo(displayedID, anchor: .center)
                    }
                }
            }
            .onAppear {
                if let displayedID {
                    proxy.scrollTo(displayedID, anchor: .center)
                }
            }
        }
    }

    private var buttons: some View {
        ForEach(Array(items.enumerated()),
                id: (\EnumeratedSequence<[Item]>.Element.element).appending(path: itemID)) { index, item in
            Button {
                onSelect(index)
            } label: {
                thumbnail(item, index == currentIndex)
            }
            .buttonStyle(.plain)
            .id(item[keyPath: itemID])
        }
    }
}

struct ViewerCarouselThumbnailFrame: View {

    let image: PlatformImage?
    let isSelected: Bool

    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.05))
            .frame(width: 48.0, height: 48.0)
            .overlay {
                if let image {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            .clipShape(.rect(cornerRadius: 4.0))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 4.0)
                        .stroke(.accent, lineWidth: 2.0)
                }
            }
            .opacity(isSelected ? 1.0 : 0.6)
            .animation(.smooth.speed(2), value: isSelected)
    }
}
