import SwiftUI

struct SwipeBackGestureDisabler: View {

    @Environment(\.swipeBackPage) private var page

    var body: some View {
        Color.clear
            .onAppear {
                page?.isSwipeDisabled = true
            }
            .onDisappear {
                page?.isSwipeDisabled = false
            }
    }
}

struct SwipeBackAnchor: NSViewRepresentable {

    var onView: (NSView) -> Void
    var onWindow: ((NSWindow) -> Void)?

    func makeNSView(context: Context) -> NSView {
        let view = SwipeBackAnchorView()
        view.onWindow = onWindow
        onView(view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) { }
}

private final class SwipeBackAnchorView: NSView {

    var onWindow: ((NSWindow) -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            onWindow?(window)
        }
    }
}

struct SwipeBackContainerModifier: ViewModifier {

    var depth: Int
    @State private var container = SwipeBackContainer()

    func body(content: Content) -> some View {
        content
            .background {
                SwipeBackAnchor { container.view = $0 } onWindow: { container.window = $0 }
            }
            .onAppear {
                SwipeBackCoordinator.shared.containerDidAppear(container, depth: depth)
            }
            .onChange(of: depth) { oldDepth, newDepth in
                SwipeBackCoordinator.shared.container(container, didChangeDepthFrom: oldDepth, to: newDepth)
            }
            .onDisappear {
                SwipeBackCoordinator.shared.containerDidDisappear(container)
            }
    }
}
