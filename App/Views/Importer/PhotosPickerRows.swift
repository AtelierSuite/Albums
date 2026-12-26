import Engine
import Photos
import SwiftUI

struct PhotosAlbumPickerRow: View {

    let collection: PHAssetCollection

    var body: some View {
        HStack(spacing: 12.0) {
            thumbnail
            VStack(alignment: .leading, spacing: 2.0) {
                Text(collection.localizedTitle ?? String(localized: "Import.Albums.Untitled", table: "Import"))
                Text(mediaCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let firstAsset {
            PhotoThumbnailView(asset: firstAsset, size: CGSize(width: 56, height: 56))
                .frame(width: 32, height: 32)
                .clipShape(.rect(cornerRadius: 4))
        } else {
            PhotosPickerRowIcon(systemImage: "photo.on.rectangle")
        }
    }

    private var firstAsset: PHAsset? {
        let fetchOptions = PHFetchOptions()
        fetchOptions.fetchLimit = 1
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return PHAsset.fetchAssets(in: collection, options: fetchOptions).firstObject
    }

    private var mediaCountText: String {
        let photoCount = assetCount(of: .image)
        let videoCount = assetCount(of: .video)
        var parts: [String] = []
        if photoCount > 0 {
            parts.append(String(localized: "Import.Count.Photos.\(photoCount)", table: "Import"))
        }
        if videoCount > 0 {
            parts.append(String(localized: "Import.Count.Videos.\(videoCount)", table: "Import"))
        }
        return parts.isEmpty ? "0" : parts.joined(separator: ", ")
    }

    private func assetCount(of mediaType: PHAssetMediaType) -> Int {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType = %d", mediaType.rawValue)
        return PHAsset.fetchAssets(in: collection, options: options).count
    }
}

struct PhotosPickerRowIcon: View {

    let systemImage: String

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color(.systemGray5))
            .frame(width: 32, height: 32)
            .overlay {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
            }
    }
}
