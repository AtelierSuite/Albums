import Engine
import Foundation
import SwiftUI

enum ExportDestination: Sendable {
    case photos
    case files(URL)
}

struct ExportPicsPayload: Identifiable, Sendable {
    let id = UUID()
    let pics: [Pic]
    let destination: ExportDestination
    let collectionID: String
}

struct ExportPicsView: View {

    enum Failure: Equatable {
        case noPhotosAccess
        case folderInaccessible
        case failed

        var title: StatusView.StatusTitle {
            switch self {
            case .noPhotosAccess:
                .custom("Share.Error.NoPhotosAccess", tableName: "Albums")
            case .folderInaccessible, .failed:
                .custom("Share.Error.Failed", tableName: "Albums")
            }
        }

        var message: StatusView.StatusTitle? {
            switch self {
            case .noPhotosAccess:
                .custom("Share.Error.NoPhotosAccess.Message", tableName: "Albums")
            case .folderInaccessible:
                .custom("Share.Error.FolderInaccessible", tableName: "Albums")
            case .failed:
                nil
            }
        }
    }

    enum Phase: Equatable {
        case exporting
        case completed(saved: Int, failed: Int)
        case failed(Failure)
    }

    @Environment(\.dismiss) private var dismiss

    var payload: ExportPicsPayload
    var onComplete: () -> Void

    @State private var phase: Phase = .exporting
    @State private var progressCurrent: Int = 0
    @State private var progressTotal: Int = 0
    @State private var hasStarted: Bool = false

    private var navigationTitleKey: LocalizedStringKey {
        switch payload.destination {
        case .photos: "Share.SaveToPhotos"
        case .files: "Share.SaveToFiles"
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .exporting:
                    StatusView(type: .inProgress,
                               title: .custom("Share.Saving", tableName: "Albums"),
                               currentCount: progressCurrent,
                               totalCount: progressTotal)
                case .completed(let saved, let failed):
                    completion(title: successTitle(saved: saved),
                               isError: false,
                               message: failed > 0
                                   ? .custom("Share.FailedCount.\(failed)", tableName: "Albums")
                                   : nil)
                case .failed(let failure):
                    completion(title: failure.title, isError: true, message: failure.message)
                }
            }
            .padding(20.0)
            .navigationTitle(Text(navigationTitleKey, tableName: "Albums"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .phonePresentationDetents([.medium])
        .macSheetSizing()
        .interactiveDismissDisabled(phase == .exporting)
        .task { await runExport() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func successTitle(saved: Int) -> StatusView.StatusTitle {
        switch payload.destination {
        case .photos:
            .custom("Share.SavedToPhotos.\(saved)", tableName: "Albums")
        case .files:
            .custom("Share.SavedToFiles.\(saved)", tableName: "Albums")
        }
    }

    @ViewBuilder
    private func completion(title: StatusView.StatusTitle, isError: Bool,
                            message: StatusView.StatusTitle?) -> some View {
        VStack(alignment: .center, spacing: 16.0) {
            StatusView(type: isError ? .error : .success, title: title, message: message)
            Button { dismiss() } label: {
                Text("Shared.OK").bold()
            }
            .tint(.accent)
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.extraLarge)
            .buttonSizing(.flexible)
        }
    }

    private func runExport() async {
        guard !hasStarted else { return }
        hasStarted = true
        progressTotal = payload.pics.count
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }

        switch payload.destination {
        case .photos:
            await exportToPhotos()
        case .files(let folderURL):
            await exportToFiles(folderURL)
        }
    }

    private func exportToPhotos() async {
        guard await PhotosSaver.authorize() else {
            finishWithError(.noPhotosAccess)
            return
        }

        let dataActor = DataActor.instance(for: payload.collectionID)
        let collectionID = payload.collectionID
        await OriginalsManager.shared.prefetchOriginals(picIDs: payload.pics.map(\.id), in: collectionID)

        var saved = 0
        var failed = 0

        for (index, pic) in payload.pics.enumerated() {
            do {
                if pic.isVideo {
                    guard let videoURL = await resolveVideoURL(for: pic, dataActor: dataActor,
                                                               collectionID: collectionID) else {
                        failed += 1
                        progressCurrent = index + 1
                        continue
                    }
                    try await PhotosSaver.save(videoURL: videoURL)
                } else {
                    guard let data = await resolveImageData(for: pic, dataActor: dataActor,
                                                            collectionID: collectionID) else {
                        failed += 1
                        progressCurrent = index + 1
                        continue
                    }
                    try await PhotosSaver.save(imageData: data)
                }
                saved += 1
            } catch {
                failed += 1
            }
            progressCurrent = index + 1
        }

        finish(saved: saved, failed: failed)
    }

    private func exportToFiles(_ folderURL: URL) async {
        guard folderURL.startAccessingSecurityScopedResource() else {
            finishWithError(.folderInaccessible)
            return
        }
        defer { folderURL.stopAccessingSecurityScopedResource() }

        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: folderURL.path) {
            do {
                try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
            } catch {
                finishWithError(.folderInaccessible)
                return
            }
        }

        var taken = Set(
            ((try? fileManager.contentsOfDirectory(atPath: folderURL.path)) ?? [])
                .map { $0.lowercased() }
        )

        let dataActor = DataActor.instance(for: payload.collectionID)
        let collectionID = payload.collectionID
        await OriginalsManager.shared.prefetchOriginals(picIDs: payload.pics.map(\.id), in: collectionID)

        var saved = 0
        var failed = 0

        for (index, pic) in payload.pics.enumerated() {
            do {
                if pic.isVideo {
                    guard let videoURL = await resolveVideoURL(for: pic, dataActor: dataActor,
                                                               collectionID: collectionID) else {
                        failed += 1
                        progressCurrent = index + 1
                        continue
                    }
                    let ext = videoURL.pathExtension.isEmpty ? "mov" : videoURL.pathExtension
                    let filename = Self.uniqueFilename(for: pic.name, fallback: pic.id,
                                                       fileExtension: ext, taken: &taken)
                    try fileManager.copyItem(at: videoURL, to: folderURL.appendingPathComponent(filename))
                } else {
                    guard let data = await resolveImageData(for: pic, dataActor: dataActor,
                                                            collectionID: collectionID) else {
                        failed += 1
                        progressCurrent = index + 1
                        continue
                    }
                    let ext = PicOriginalExporter.imageFileExtension(for: data)
                    let filename = Self.uniqueFilename(for: pic.name, fallback: pic.id,
                                                       fileExtension: ext, taken: &taken)
                    try data.write(to: folderURL.appendingPathComponent(filename), options: .atomic)
                }
                saved += 1
            } catch {
                failed += 1
            }
            progressCurrent = index + 1
        }

        finish(saved: saved, failed: failed)
    }

    private func resolveImageData(for pic: Pic, dataActor: DataActor, collectionID: String) async -> Data? {
        if let data = await dataActor.imageData(forPicWithID: pic.id) {
            return data
        }
        return await OriginalsManager.shared.fetchOriginal(picID: pic.id, in: collectionID,
                                                           timeoutSeconds: 60, retries: 2)
    }

    private func resolveVideoURL(for pic: Pic, dataActor: DataActor, collectionID: String) async -> URL? {
        if let url = await dataActor.videoURL(forPicWithID: pic.id) {
            return url
        }
        return await OriginalsManager.shared.materializedVideoURL(picID: pic.id, in: collectionID)
    }

    private func finish(saved: Int, failed: Int) {
        if saved > 0 {
            onComplete()
            withAnimation(.smooth.speed(2.0)) {
                phase = .completed(saved: saved, failed: failed)
            }
            Haptics.notify(.success)
        } else {
            finishWithError(.failed)
        }
    }

    private func finishWithError(_ failure: Failure) {
        withAnimation(.smooth.speed(2.0)) {
            phase = .failed(failure)
        }
        Haptics.notify(.error)
    }

    private static func uniqueFilename(for name: String, fallback: String,
                                       fileExtension: String, taken: inout Set<String>) -> String {
        let stem = PicOriginalExporter.filenameStem(from: name)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = (stem.isEmpty || stem == "." || stem == "..") ? fallback : String(stem.prefix(120))
        var candidate = "\(base).\(fileExtension)"
        var suffix = 2
        while taken.contains(candidate.lowercased()) {
            candidate = "\(base) \(suffix).\(fileExtension)"
            suffix += 1
        }
        taken.insert(candidate.lowercased())
        return candidate
    }
}
