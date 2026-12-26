import AppIntents
import SwiftUI
import WidgetKit

struct PhotostandEntryView: SwiftUI.View {
    var entry: PhotostandProvider.Entry

    var body: some SwiftUI.View {
        Group {
            if let pic = entry.pic,
               let image = WidgetImage.image(from: pic.imageData) {
                GeometryReader { geometry in
                    image
                        .resizable()
                        .widgetAccentedRenderingMode(.fullColor)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                        .clipped()
                }
            } else {
                placeholder
            }
        }
    }

    var placeholder: some SwiftUI.View {
        VStack(spacing: 4) {
            Image(systemName: entry.isLocked ? "lock.fill" : "photo.on.rectangle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            if entry.isLocked {
                Text("Widget.Placeholder.Locked", tableName: "Widgets")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if entry.albumID == nil {
                Text("Photostand.Placeholder.SelectAlbum", tableName: "Widgets")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Photostand.Placeholder.NoPics", tableName: "Widgets")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct Photostand: Widget {
    let kind: String = "Photostand"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SelectAlbumIntent.self,
            provider: PhotostandProvider()
        ) { entry in
            PhotostandEntryView(entry: entry)
                .containerBackground(for: .widget) {
                    Color.widgetBackground
                }
                .widgetURL(URL.widgetDestination(albumID: entry.albumID, libraryID: entry.libraryID,
                                                 picID: entry.pic?.id))
        }
        .configurationDisplayName(Text("Photostand.DisplayName", tableName: "Widgets"))
        .description(Text("Photostand.Description", tableName: "Widgets"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
