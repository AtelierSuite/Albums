#if os(macOS)
import AppKit
#endif
import CoreTransferable
import Engine
import Foundation
import os
import SwiftUI
import UniformTypeIdentifiers

enum Drop: Transferable {
    case album(AlbumTransferable)
    case pic(PicTransferable)
    case file(URL)
    case importedPhoto(Image)

    static let acceptedContentTypes: [UTType] = [.album, .picture, .image, .movie, .url, .fileURL]

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { Drop.album($0) }
        ProxyRepresentation { Drop.pic($0) }
        // Browsers also offer the image's web URL, which may need auth (e.g. Pixiv), so prefer the dragged bytes.
        FileRepresentation(importedContentType: .image) { received in
            if let picID = Drop.consumeDraggedPicID(for: received.file) {
                return Drop.pic(PicTransferable(id: picID))
            }
            return Drop.file(try tempCopy(of: received.file))
        }
        FileRepresentation(importedContentType: .movie) { received in
            if let picID = Drop.consumeDraggedPicID(for: received.file) {
                return Drop.pic(PicTransferable(id: picID))
            }
            return Drop.file(try tempCopy(of: received.file))
        }
        ProxyRepresentation { url in
            if let picID = Drop.consumeDraggedPicID(for: url) {
                return Drop.pic(PicTransferable(id: picID))
            }
            return Drop.file(url)
        }
        ProxyRepresentation { Drop.importedPhoto($0) }
    }

    var album: AlbumTransferable? {
        if case .album(let album) = self { return album }
        return nil
    }

    var pic: PicTransferable? {
        if case .pic(let pic) = self { return pic }
        return nil
    }

    var file: URL? {
        if case .file(let url) = self { return url }
        return nil
    }

    var importedPhoto: Image? {
        if case .importedPhoto(let importedPhoto) = self { return importedPhoto }
        return nil
    }

    @MainActor
    static func load(from providers: [NSItemProvider]) async -> [Drop] {
        var drops: [Drop] = []
        for provider in providers {
            guard let drop = await loadDrop(from: provider) else { continue }
            if case .file(let fileURL) = drop, fileURL.isFileURL,
               let webURL = await loadWebURL(from: provider) {
                drops.append(.file(renamed(fileURL, toImageNameIn: webURL)))
            } else {
                drops.append(drop)
            }
        }
        return drops
    }

    @MainActor
    private static func loadDrop(from provider: NSItemProvider) async -> Drop? {
        if provider.hasItemConformingToTypeIdentifier(UTType.album.identifier),
           let album = await loadTransferable(AlbumTransferable.self, from: provider) {
            return .album(album)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.picture.identifier),
           let pic = await loadTransferable(PicTransferable.self, from: provider) {
            return .pic(pic)
        }
        return await loadTransferable(Drop.self, from: provider)
    }

    @MainActor
    private static func loadTransferable<T: Transferable & Sendable>(
        _ type: T.Type, from provider: NSItemProvider
    ) async -> T? {
        await withCheckedContinuation { continuation in
            _ = provider.loadTransferable(type: type) { result in
                continuation.resume(returning: try? result.get())
            }
        }
    }

    @MainActor
    private static func loadWebURL(from provider: NSItemProvider) async -> URL? {
        guard provider.canLoadObject(ofClass: URL.self) else { return nil }
        let url: URL? = await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                continuation.resume(returning: url)
            }
        }
        guard let url, !url.isFileURL else { return nil }
        return url
    }

    private static func renamed(_ fileURL: URL, toImageNameIn webURL: URL) -> URL {
        let name = webURL.lastPathComponent
        guard let webType = UTType(filenameExtension: webURL.pathExtension), webType.conforms(to: .image),
              let fileType = UTType(filenameExtension: fileURL.pathExtension), fileType.conforms(to: .image),
              name != fileURL.lastPathComponent
        else { return fileURL }
        let destination = fileURL.deletingLastPathComponent().appendingPathComponent(name)
        guard (try? FileManager.default.moveItem(at: fileURL, to: destination)) != nil else { return fileURL }
        return destination
    }

    #if os(macOS)
    // SwiftUI's providers hide the image data behind Safari's file promise; reading promise types can block.
    @MainActor
    static func browserImages(on pasteboard: NSPasteboard = NSPasteboard(name: .drag)) -> [Drop] {
        let internalTypes = [UTType.album, .picture].map { NSPasteboard.PasteboardType($0.identifier) }
        var drops: [Drop] = []
        for item in pasteboard.pasteboardItems ?? [] {
            guard item.availableType(from: internalTypes) == nil,
                  let webURL = item.string(forType: .URL).flatMap(URL.init(string:)), !webURL.isFileURL,
                  let imageType = item.types.lazy.compactMap({ UTType($0.rawValue) })
                      .first(where: { $0.conforms(to: .image) && $0 != .tiff }),
                  let data = item.data(forType: NSPasteboard.PasteboardType(imageType.identifier)), !data.isEmpty,
                  let fileURL = try? tempFile(for: data, type: imageType)
            else { return [] }
            drops.append(.file(renamed(fileURL, toImageNameIn: webURL)))
        }
        return drops
    }

    private static func tempFile(for data: Data, type: UTType) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(Pic.newFilename()).deletingPathExtension()
            .appendingPathExtension(for: type)
        try data.write(to: url)
        return url
    }
    #endif

    private struct DraggedPicRecord {
        let picID: String
        let path: String
        let filename: String
        let byteSize: Int64
        let timestamp: Date
    }

    private static let recentDraggedPics = OSAllocatedUnfairLock<[DraggedPicRecord]>(initialState: [])

    static func registerDraggedPicFile(_ url: URL, picID: String) {
        let path = url.standardizedFileURL.path
        let byteSize = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? -1
        let now = Date()
        recentDraggedPics.withLock { records in
            records.removeAll { now.timeIntervalSince($0.timestamp) > 15.0 }
            records.append(DraggedPicRecord(
                picID: picID,
                path: path,
                filename: url.lastPathComponent,
                byteSize: byteSize,
                timestamp: now
            ))
        }
    }

    static func consumeDraggedPicID(for receivedURL: URL) -> String? {
        let path = receivedURL.standardizedFileURL.path
        let filename = receivedURL.lastPathComponent
        let byteSize = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? -1
        let now = Date()
        return recentDraggedPics.withLock { records in
            records.removeAll { now.timeIntervalSince($0.timestamp) > 15.0 }
            if let index = records.firstIndex(where: { $0.path == path }) {
                return records.remove(at: index).picID
            }
            if byteSize >= 0,
               let index = records.firstIndex(where: { $0.filename == filename && $0.byteSize == byteSize }) {
                return records.remove(at: index).picID
            }
            return nil
        }
    }

    private static func tempCopy(of source: URL) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: dest)
        return dest
    }
}

extension View {
    func dropDestination(forDrops action: @escaping @MainActor ([Drop]) -> Void) -> some View {
        onDrop(of: Drop.acceptedContentTypes, isTargeted: nil) { providers in
            #if os(macOS)
            let browserImages = Drop.browserImages()
            if !browserImages.isEmpty {
                action(browserImages)
                return true
            }
            #endif
            Task { @MainActor in
                let drops = await Drop.load(from: providers)
                if !drops.isEmpty { action(drops) }
            }
            return true
        }
    }
}
