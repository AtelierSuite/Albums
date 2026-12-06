import SwiftUI

extension View {
    @ViewBuilder
    func macSpinnerSize() -> some View {
        #if os(macOS)
        controlSize(.small)
        #else
        self
        #endif
    }
}
