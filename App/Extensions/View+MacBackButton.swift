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
    func macSwipeBackContainer() -> some View {
        #if os(macOS)
        modifier(SwipeBackContainerModifier())
        #else
        self
        #endif
    }
}
