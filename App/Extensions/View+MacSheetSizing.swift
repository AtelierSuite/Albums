import SwiftUI

extension View {
    @ViewBuilder
    func macSheetSizing() -> some View {
        #if os(macOS)
        modifier(ResizableSheetSizing())
            .appLockCover()
        #else
        self
        #endif
    }
}

