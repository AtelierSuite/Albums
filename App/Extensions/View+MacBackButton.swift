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
}
