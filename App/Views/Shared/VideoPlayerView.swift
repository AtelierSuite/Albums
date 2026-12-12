import AVKit
import Combine
import SwiftUI

#if os(macOS)
struct VideoPlayerView: NSViewRepresentable {
    let player: AVPlayer

    @AppStorage(viewerLoopVideosKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var isLooping: Bool = false

    func makeCoordinator() -> VideoPlayerCoordinator {
        VideoPlayerCoordinator()
    }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.allowsVideoFrameAnalysis = false
        view.allowsPictureInPicturePlayback = true
        view.pictureInPictureDelegate = context.coordinator
        context.coordinator.configure(view: view, player: player, isLooping: isLooping) { newValue in
            isLooping = newValue
        }
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player {
            view.player = player
        }
        context.coordinator.configure(view: view, player: player, isLooping: isLooping) { newValue in
            isLooping = newValue
        }
    }
}
#else
struct VideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    @AppStorage(viewerLoopVideosKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var isLooping: Bool = false

    func makeCoordinator() -> VideoPlayerCoordinator {
        VideoPlayerCoordinator()
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsVideoFrameAnalysis = false
        controller.allowsPictureInPicturePlayback = true
        controller.delegate = context.coordinator
        context.coordinator.configure(player: player, isLooping: isLooping)
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
        context.coordinator.configure(player: player, isLooping: isLooping)
    }
}
#endif

@MainActor
final class VideoPlayerCoordinator: NSObject {
    // Keep coordinator alive while PiP is active so loop observation survives viewer dismissal.
    private static var activePiPCoordinators: [ObjectIdentifier: VideoPlayerCoordinator] = [:]

    private weak var player: AVPlayer?
    private var endObserver: AnyCancellable?
    private var isLooping: Bool = false

    #if os(macOS)
    private var hasConfiguredMenu: Bool = false
    private var onLoopChange: ((Bool) -> Void)?
    private var loopMenuItem: NSMenuItem?

    func configure(view: AVPlayerView, player: AVPlayer, isLooping: Bool,
                   onLoopChange: @escaping (Bool) -> Void) {
        self.onLoopChange = onLoopChange
        attach(player: player)
        if !hasConfiguredMenu {
            hasConfiguredMenu = true
            let item = NSMenuItem(
                title: String(localized: "Shared.Loop"),
                action: #selector(toggleLoop),
                keyEquivalent: ""
            )
            item.image = NSImage(systemSymbolName: "repeat", accessibilityDescription: nil)
            item.target = self
            let menu = NSMenu()
            menu.addItem(item)
            view.actionPopUpButtonMenu = menu
            self.loopMenuItem = item
            self.isLooping = isLooping
            applyLoopState()
        } else if self.isLooping != isLooping {
            self.isLooping = isLooping
            applyLoopState()
        }
    }

    @objc private func toggleLoop() {
        isLooping.toggle()
        applyLoopState()
        onLoopChange?(isLooping)
    }
    #else
    func configure(player: AVPlayer, isLooping: Bool) {
        attach(player: player)
        if self.isLooping != isLooping {
            self.isLooping = isLooping
            applyLoopState()
        }
    }
    #endif

    private func attach(player: AVPlayer) {
        guard self.player !== player else { return }
        self.player = player
        player.actionAtItemEnd = isLooping ? .none : .pause
        endObserver = NotificationCenter.default
            .publisher(for: .AVPlayerItemDidPlayToEndTime)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                let endedItem = notification.object as? AVPlayerItem
                MainActor.assumeIsolated {
                    self?.handlePlaybackEnded(item: endedItem)
                }
            }
    }

    private func applyLoopState() {
        player?.actionAtItemEnd = isLooping ? .none : .pause
        #if os(macOS)
        loopMenuItem?.state = isLooping ? .on : .off
        #endif
    }

    private func handlePlaybackEnded(item: AVPlayerItem?) {
        guard isLooping, let player, item === player.currentItem else { return }
        player.seek(to: .zero)
        player.play()
    }

    private func retainForPiP() {
        Self.activePiPCoordinators[ObjectIdentifier(self)] = self
    }

    private func releaseFromPiP() {
        Self.activePiPCoordinators.removeValue(forKey: ObjectIdentifier(self))
    }
}

#if os(macOS)
extension VideoPlayerCoordinator: AVPlayerViewPictureInPictureDelegate {
    nonisolated func playerViewWillStartPicture(inPicture playerView: AVPlayerView) {
        Task { @MainActor in
            retainForPiP()
        }
    }

    nonisolated func playerViewDidStopPicture(inPicture playerView: AVPlayerView) {
        Task { @MainActor in
            releaseFromPiP()
        }
    }

    nonisolated func playerView(_ playerView: AVPlayerView,
                                failedToStartPictureInPictureWithError error: any Error) {
        Task { @MainActor in
            releaseFromPiP()
        }
    }
}
#else
extension VideoPlayerCoordinator: AVPlayerViewControllerDelegate {
    nonisolated func playerViewControllerWillStartPictureInPicture(
        _ playerViewController: AVPlayerViewController
    ) {
        Task { @MainActor in
            retainForPiP()
        }
    }

    nonisolated func playerViewControllerDidStopPictureInPicture(
        _ playerViewController: AVPlayerViewController
    ) {
        Task { @MainActor in
            releaseFromPiP()
        }
    }

    nonisolated func playerViewController(
        _ playerViewController: AVPlayerViewController,
        failedToStartPictureInPictureWithError error: any Error
    ) {
        Task { @MainActor in
            releaseFromPiP()
        }
    }
}
#endif
