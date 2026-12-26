import Engine
import SwiftUI

struct PicsGrid<Content: View>: View {

    var namespace: Namespace.ID

    var pics: [Pic]
    var placeholderCount: Int = 0
    @Binding var isSelecting: Bool
    @State var enableSelection: Bool = true
    var columnCount: Int = 4
    var onColumnCountChange: ((Int) -> Void)?
    var style: ViewStyle = .grid
    var highlightedPicID: String?
    var isSelected: ((Pic) -> Bool)?
    var onSelect: (Pic) -> Void
    var selectedCount: () -> Int
    var onRename: ((Pic) -> Void)?
    var onTogglePin: ((Pic) -> Void)?
    var onDelete: ((Pic) -> Void)?
    @ViewBuilder var moveMenu: (Pic) -> Content

    private static var selectionSpace: String { "PicsGridSelectionSpace" }

    @State var gridWidth: CGFloat = 0.0
    @State private var anchorIndex: Int?
    @State private var paintSelected: Bool = false
    @State private var paintedRange: ClosedRange<Int>?
    @State private var originalSelected: [Int: Bool] = [:]
    @State private var aspectRatios: [String: CGFloat] = [:]

    var body: some View {
        Group {
            if style == .masonry {
                masonryGrid
            } else {
                PinchZoomGrid(columnCount: fittedColumnCount,
                              itemCount: pics.count + min(placeholderCount, fittedColumnCount * 10),
                              range: GridColumnLimit.pics.range(width: gridWidth),
                              cropsToTop: true,
                              onColumnCountChange: onColumnCountChange,
                              cachedImage: cachedThumbnail(at:),
                              loadImage: loadThumbnail(at:)) {
                    squareGrid
                }
            }
        }
        .coordinateSpace(.named(Self.selectionSpace))
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            gridWidth = width
        }
        .gesture(SelectionPanGesture(isEnabled: isSelecting && style != .masonry,
                                     coordinateSpace: Self.selectionSpace,
                                     onChange: { updateSelection(at: $0) },
                                     onEnd: { resetSelectionDrag() }))
    }

    var fittedColumnCount: Int {
        GridColumnLimit.pics.columns(columnCount, width: gridWidth)
    }

    private var squareGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2.0), count: fittedColumnCount),
                  spacing: 2.0) {
            ForEach(pics) { pic in
                picCell(for: pic, maintainsAspectRatio: false)
            }
            if placeholderCount > 0 {
                let visiblePlaceholders = min(placeholderCount, fittedColumnCount * 10)
                ForEach(0..<visiblePlaceholders, id: \.self) { _ in
                    placeholderCell
                }
            }
        }
    }

    private var masonryGrid: some View {
        MasonryGrid(items: masonryItems,
                    columnCount: fittedColumnCount,
                    range: GridColumnLimit.pics.range(width: gridWidth),
                    width: gridWidth,
                    includedID: highlightedPicID,
                    onColumnCountChange: onColumnCountChange) { index in
            if index < pics.count {
                picCell(for: pics[index], maintainsAspectRatio: true)
            } else {
                placeholderCell
            }
        } morphCell: { index in
            if index < pics.count {
                picCellBase(for: pics[index], maintainsAspectRatio: true)
            } else {
                placeholderCell
            }
        }
    }

    @ViewBuilder
    private func picCell(for pic: Pic, maintainsAspectRatio: Bool) -> some View {
        picCellBase(for: pic, maintainsAspectRatio: maintainsAspectRatio)
            .modifier(DeferredOverlayModifier {
                Color.clear
                    .contentShape(.rect)
                    .modifier(PicExportDraggableModifier(pic: pic, isSelecting: isSelecting))
                    .contextMenu {
                        picContextMenu(for: pic)
                    } preview: {
                        PicPreview(picID: pic.id)
                    }
            })
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("pic:\(pic.name)")
            .onTapGesture {
                onSelect(pic)
            }
            .matchedTransitionSource(id: pic.id, in: namespace)
    }

    func picCellBase(for pic: Pic, maintainsAspectRatio: Bool) -> some View {
        PicLabel(pic: pic,
                 maintainsAspectRatio: maintainsAspectRatio,
                 showsPinBadge: onTogglePin != nil && pic.isPinned,
                 usesCompactBadges: usesCompactBadges(columns: fittedColumnCount),
                 onAspectRatio: maintainsAspectRatio ? { ratio in
                     if abs(aspectRatio(for: pic) - ratio) > 0.001 {
                         aspectRatios[pic.id] = ratio
                     }
                 } : nil)
            .overlay {
                if highlightedPicID == pic.id {
                    RoundedRectangle(cornerRadius: 4.0)
                        .strokeBorder(.tint, lineWidth: 3.0)
                        .transition(.opacity)
                }
            }
            .overlay {
                if isSelecting {
                    if let isSelected {
                        ZStack(alignment: .bottomTrailing) {
                            SelectionOverlay(isSelected(pic))
                            Color.clear
                        }
                        .transition(.opacity.animation(.smooth.speed(2.0)))
                    }
                }
            }
            .contentShape(.rect)
    }

    @ViewBuilder
    private func picContextMenu(for pic: Pic) -> some View {
        if !isSelecting {
            if enableSelection {
                Button("Shared.Select", systemImage: "checkmark.circle") {
                    doWithAnimation {
                        isSelecting = true
                        onSelect(pic)
                    }
                }
                Divider()
            }
            Button("Shared.Copy", systemImage: "doc.on.doc") {
                copy(pic)
            }
            ShareLink(item: PicShareable(pic: pic),
                      preview: SharePreview(pic.name,
                                            image: PicShareable(pic: pic))) {
                Label("Shared.Share", systemImage: "square.and.arrow.up")
            }
            pinMenuItem(for: pic)
            if let onRename {
                Divider()
                Button("Shared.Rename", systemImage: "pencil") {
                    onRename(pic)
                }
            }
            Divider()
            if let albumID = pic.containingAlbumID {
                Button("Shared.SetAsCover", systemImage: "photo") {
                    Task {
                        await DataActor.shared.setAsAlbumCover(for: pic.id)
                        AlbumCoverCache.shared.removeImages(forAlbumID: albumID)
                    }
                }
            }
            Divider()
            moveMenu(pic)
            if let onDelete {
                Divider()
                Button("Shared.Delete", systemImage: "trash", role: .destructive) {
                    onDelete(pic)
                }
            }
        }
    }

    private func copy(_ pic: Pic) {
        Task {
            guard let data = await PicOriginalExporter.imageData(
                forPicID: pic.id, in: DataActor.shared.collectionID
            ), let image = PlatformImage(data: data) else { return }
            UIPasteboard.general.image = image
            Haptics.notify(.success)
            CopiedToast.showCopied()
        }
    }

    private func resetSelectionDrag() {
        anchorIndex = nil
        paintedRange = nil
        originalSelected.removeAll()
    }

    private func picIndex(at location: CGPoint) -> Int? {
        guard gridWidth > 0.0, fittedColumnCount > 0,
              location.x >= 0.0, location.y >= 0.0 else {
            return nil
        }
        let spacing = 2.0
        let itemWidth = (gridWidth - spacing * Double(fittedColumnCount - 1)) / Double(fittedColumnCount)
        guard itemWidth > 0.0 else { return nil }
        let pitch = itemWidth + spacing
        let column = Int(location.x / pitch)
        let row = Int(location.y / pitch)
        guard column >= 0, column < fittedColumnCount else { return nil }
        let index = row * fittedColumnCount + column
        guard index >= 0, index < pics.count else { return nil }
        return index
    }

    private func setSelected(_ index: Int, _ selected: Bool) {
        let pic = pics[index]
        if (isSelected?(pic) ?? false) != selected {
            onSelect(pic)
        }
    }

    private func updateSelection(at location: CGPoint) {
        guard let current = picIndex(at: location) else { return }
        guard let anchor = anchorIndex else {
            let original = isSelected?(pics[current]) ?? false
            originalSelected[current] = original
            paintSelected = !original
            anchorIndex = current
            paintedRange = current...current
            setSelected(current, paintSelected)
            Haptics.selectionChanged()
            return
        }
        let newRange = min(anchor, current)...max(anchor, current)
        if newRange == paintedRange { return }
        if let old = paintedRange {
            for index in old where !newRange.contains(index) {
                setSelected(index, originalSelected[index] ?? false)
            }
        }
        for index in newRange where !(paintedRange?.contains(index) ?? false) {
            if originalSelected[index] == nil {
                originalSelected[index] = isSelected?(pics[index]) ?? false
            }
            setSelected(index, paintSelected)
        }
        paintedRange = newRange
        Haptics.selectionChanged()
    }
}

extension PicsGrid {
    var placeholderCell: some View {
        Rectangle()
            .fill(.primary.opacity(0.05))
            .aspectRatio(1.0, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 4.0))
    }

    var masonryItems: [MasonryItem] {
        let visiblePlaceholders = min(placeholderCount, fittedColumnCount * 10)
        return pics.map { MasonryItem(id: $0.id, aspectRatio: aspectRatio(for: $0)) }
            + (0..<visiblePlaceholders).map { MasonryItem(id: "placeholder-\($0)", aspectRatio: 1.0) }
    }

    func cachedThumbnail(at index: Int) -> PlatformImage? {
        guard index < pics.count else { return nil }
        return ThumbnailCache.shared.image(forKey: pics[index].id)
    }

    func loadThumbnail(at index: Int) async -> PlatformImage? {
        guard index < pics.count else { return nil }
        return await ThumbnailCache.shared.thumbnail(for: pics[index])
    }

    func aspectRatio(for pic: Pic) -> CGFloat {
        aspectRatios[pic.id] ?? pic.thumbnailAspectRatio ?? 1.0
    }

    func usesCompactBadges(columns: Int) -> Bool {
        guard gridWidth > 0.0, columns > 0 else { return false }
        let itemWidth = (gridWidth - 2.0 * Double(columns - 1)) / Double(columns)
        return itemWidth < 60.0
    }

    @ViewBuilder
    func pinMenuItem(for pic: Pic) -> some View {
        if let onTogglePin {
            Divider()
            PinButton(isPinned: pic.isPinned) {
                onTogglePin(pic)
            }
        }
    }
}

struct PicShareable: Transferable {
    let picID: String
    let name: String
    let isVideo: Bool

    init(pic: Pic) {
        picID = pic.id
        name = pic.name
        isVideo = pic.isVideo
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { shareable in
            guard let data = await PicOriginalExporter.imageData(
                forPicID: shareable.picID, in: DataActor.shared.collectionID
            ), let pngData = PlatformImage(data: data)?.pngData() else {
                throw PicExportError.unavailable
            }
            return pngData
        }
        .exportingCondition { !$0.isVideo }
        FileRepresentation(exportedContentType: .movie) { shareable in
            guard let url = await PicOriginalExporter.videoFileURL(
                forPicID: shareable.picID, name: shareable.name
            ) else {
                throw PicExportError.unavailable
            }
            return SentTransferredFile(url)
        }
        .exportingCondition { $0.isVideo }
        ProxyRepresentation { shareable in
            guard let url = await PicOriginalExporter.videoFileURL(
                forPicID: shareable.picID, name: shareable.name
            ) else {
                throw PicExportError.unavailable
            }
            return url
        }
        .exportingCondition { $0.isVideo }
    }
}

struct PicPreview: View {
    let picID: String

    @State private var image: PlatformImage?

    var body: some View {
        Group {
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Rectangle()
                    .fill(.primary.opacity(0.05))
                    .frame(width: 200, height: 200)
            }
        }
        .task {
            if let thumbData = await DataActor.shared.thumbnailData(forPicWithID: picID),
               let uiImage = PlatformImage(data: thumbData) {
                image = uiImage
            }
        }
    }
}
