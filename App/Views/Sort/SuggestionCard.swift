import Engine
import SwiftUI

struct SuggestionCard: View {

    @Bindable var suggestion: EntitySuggestion
    var dataActor: DataActor

    private var chosenMatch: AlbumMatch? {
        guard let selected = suggestion.selectedAlbumID else { return nil }
        return suggestion.matches.first { $0.albumID == selected }
    }

    private var isIncluded: Bool { suggestion.selectedAlbumID != nil }

    var body: some View {
        Button {
            withAnimation(.smooth.speed(2.0)) { toggleInclusion() }
        } label: {
            VStack(spacing: 6.0) {
                Color.clear
                    .aspectRatio(1.0, contentMode: .fit)
                    .overlay {
                        PicLabel(pic: suggestion.pic)
                    }
                    .clipShape(.rect(cornerRadius: 10.0))
                    .overlay {
                        if !suggestion.matches.isEmpty {
                            SelectionOverlay(isIncluded)
                        }
                    }
                    .overlay(alignment: .topLeading) { medoidBadge }

                VStack(spacing: 2.0) {
                    Text(suggestion.pic.name)
                        .font(.caption)
                        .lineLimit(1)
                    confidenceLabel
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(suggestion.matches.isEmpty)
        .contextMenu { destinationMenuContent }
    }

    private func toggleInclusion() {
        if isIncluded {
            suggestion.selectedAlbumID = nil
        } else {
            suggestion.selectedAlbumID = suggestion.topMatch?.albumID
        }
    }

    @ViewBuilder
    private var medoidBadge: some View {
        if let medoidID = chosenMatch?.medoidPicID ?? suggestion.topMatch?.medoidPicID {
            MedoidThumbnail(picID: medoidID, dataActor: dataActor)
                .frame(width: 30.0, height: 30.0)
                .clipShape(.rect(cornerRadius: 6.0))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.0)
                        .strokeBorder(.white, lineWidth: 1.5)
                )
                .shadow(color: .black.opacity(0.3), radius: 2.0, x: 0, y: 1.0)
                .padding(6.0)
        }
    }

    @ViewBuilder
    private var confidenceLabel: some View {
        if suggestion.isUnanalyzable {
            Label(String(localized: "Sort.Unanalyzable", table: "Photos"),
                  systemImage: "questionmark.square.dashed")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } else {
            let confidence = suggestion.topMatch?.confidence ?? .none
            Label(Self.confidenceText(confidence), systemImage: Self.confidenceIcon(confidence))
                .font(.caption2)
                .foregroundStyle(Self.confidenceColor(confidence))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var destinationMenuContent: some View {
        ForEach(suggestion.matches) { match in
            Button {
                suggestion.selectedAlbumID = match.albumID
            } label: {
                if suggestion.selectedAlbumID == match.albumID {
                    Label(match.albumName, systemImage: "checkmark")
                } else {
                    Text(verbatim: match.albumName)
                }
            }
        }
        if !suggestion.matches.isEmpty {
            Divider()
            Button(role: .destructive) {
                suggestion.selectedAlbumID = nil
            } label: {
                Label(String(localized: "Sort.Skip", table: "Photos"), systemImage: "xmark")
            }
        }
    }

    static func confidenceText(_ confidence: SortConfidence) -> String {
        switch confidence {
        case .strong: String(localized: "Sort.Confidence.Strong", table: "Photos")
        case .likely: String(localized: "Sort.Confidence.Likely", table: "Photos")
        case .weak: String(localized: "Sort.Confidence.Weak", table: "Photos")
        case .none: String(localized: "Sort.NoSuggestion", table: "Photos")
        }
    }

    static func confidenceIcon(_ confidence: SortConfidence) -> String {
        switch confidence {
        case .strong: "checkmark.seal.fill"
        case .likely: "checkmark.circle"
        case .weak: "questionmark.circle"
        case .none: "minus.circle"
        }
    }

    static func confidenceColor(_ confidence: SortConfidence) -> Color {
        switch confidence {
        case .strong: .green
        case .likely: .accent
        case .weak: .orange
        case .none: .secondary
        }
    }
}

// MARK: - Medoid Thumbnail

struct MedoidThumbnail: View {

    let picID: String
    var dataActor: DataActor

    @State private var image: PlatformImage?

    init(picID: String, dataActor: DataActor) {
        self.picID = picID
        self.dataActor = dataActor
        _image = State(initialValue: ThumbnailCache.shared.image(forKey: picID))
    }

    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.05))
            .overlay {
                if let image {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .task(id: picID) {
                if let cached = ThumbnailCache.shared.image(forKey: picID) {
                    image = cached
                    return
                }
                guard let data = await dataActor.thumbnailData(forPicWithID: picID),
                      let prepared = await Self.prepare(data) else { return }
                ThumbnailCache.shared.setImage(prepared, forKey: picID)
                guard !Task.isCancelled else { return }
                image = prepared
            }
    }

    @concurrent
    nonisolated private static func prepare(_ data: Data) async -> PlatformImage? {
        guard let image = PlatformImage(data: data) else { return nil }
        return await image.byPreparingForDisplay()
    }
}
