import SwiftUI

extension View {
    @ViewBuilder
    func macBackButton() -> some View {
        #if os(macOS)
        modifier(MacBackButtonModifier())
        #else
        self
        #endif
    }

    @ViewBuilder
    func macSwipeBackContainer(depth: Int) -> some View {
        #if os(macOS)
        modifier(SwipeBackContainerModifier(depth: depth))
        #else
        self
        #endif
    }
}
