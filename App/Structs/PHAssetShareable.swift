import AVFoundation
import Engine
import Photos
import SwiftUI

struct PHAssetShareable: Transferable {
    let localIdentifier: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { shareable in
            try await withCheckedThrowingContinuation { continuation in
                let results = PHAsset.fetchAssets(withLocalIdentifiers: [shareable.localIdentifier], options: nil)
                guard let asset = results.firstObject else {
                    continuation.resume(throwing: PicExportError.unavailable)
                    return
                }
                let manager = PHCachingImageManager.default()
                let options = PHImageRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.isNetworkAccessAllowed = true
                options.isSynchronous = false
                manager.requestImage(for: asset, targetSize: PHImageManagerMaximumSize,
                                     contentMode: .default, options: options) { result, _ in
                    if let result, let pngData = result.pngData() {
                        continuation.resume(returning: pngData)
                    } else {
                        continuation.resume(throwing: PicExportError.unavailable)
                    }
                }
            }
        }
    }
}

struct PHAssetVideoShareable: Transferable {
    let localIdentifier: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .quickTimeMovie) { shareable in
            SentTransferredFile(try await export(assetID: shareable.localIdentifier))
        }
        // Share extensions can fail to copy the file representation, but can still read a file URL.
        ProxyRepresentation { shareable in
            try await export(assetID: shareable.localIdentifier)
        }
    }

    private static func export(assetID: String) async throws -> URL {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else {
            throw PicExportError.unavailable
        }
        let modified = Int(asset.modificationDate?.timeIntervalSince1970 ?? 0)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(assetID.replacingOccurrences(of: "/", with: "-"))-\(modified)")
        let filename = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? "Video"
        let url = directory
            .appendingPathComponent((filename as NSString).deletingPathExtension)
            .appendingPathExtension("mov")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        let session: AVAssetExportSession? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestExportSession(
                forVideo: asset, options: options, exportPreset: AVAssetExportPresetPassthrough
            ) { session, _ in
                nonisolated(unsafe) let result = session
                continuation.resume(returning: result)
            }
        }
        guard let session else { throw PicExportError.unavailable }
        let partialURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        try await session.export(to: partialURL, as: .mov)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: partialURL, to: url)
        return url
    }
}
