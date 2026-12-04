import SwiftUI

extension View {
    @ViewBuilder
    func formRowButton() -> some View {
        #if os(macOS)
        buttonStyle(.plain)
            .contentShape(.rect)
        #else
        self
        #endif
    }
}
