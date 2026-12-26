#if os(iOS)
import SwiftUI

struct LockCoverWindow: UIViewRepresentable {

    var isPresented: Bool
    var auth: AuthenticationManager

    func makeUIView(context: Context) -> LockCoverAnchorView {
        LockCoverAnchorView(auth: auth)
    }

    func updateUIView(_ view: LockCoverAnchorView, context: Context) {
        view.isCoverPresented = isPresented
    }
}

final class LockCoverAnchorView: UIView {

    private let auth: AuthenticationManager
    private var coverWindow: UIWindow?

    var isCoverPresented: Bool = false {
        didSet { updateCover() }
    }

    init(auth: AuthenticationManager) {
        self.auth = auth
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateCover()
    }

    private func updateCover() {
        if isCoverPresented {
            showCover()
        } else {
            hideCover()
        }
    }

    private func showCover() {
        guard coverWindow == nil, let window, let scene = window.windowScene else { return }
        window.endEditing(true)
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = .alert + 1
        cover.accessibilityViewIsModal = true
        cover.rootViewController = UIHostingController(rootView: LockScreenView().environment(auth))
        cover.makeKeyAndVisible()
        coverWindow = cover
    }

    private func hideCover() {
        guard let cover = coverWindow else { return }
        coverWindow = nil
        window?.makeKey()
        UIView.animate(withDuration: 0.3) {
            cover.alpha = 0.0
        } completion: { _ in
            cover.isHidden = true
        }
    }
}
#endif
