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

    func makeNSView(context: Context) -> NSView {
        let view = SwipeBackAnchorView()
        onView(view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) { }
}

private final class SwipeBackAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

struct SwipeBackContainerModifier: ViewModifier {

    @State private var container = SwipeBackContainer()

    func body(content: Content) -> some View {
        content
            .background {
                SwipeBackAnchor { container.view = $0 }
            }
            .onAppear {
                SwipeBackCoordinator.shared.containerDidAppear(container)
            }
            .onDisappear {
                SwipeBackCoordinator.shared.containerDidDisappear(container)
            }
    }
}
