import Engine
import SwiftUI

extension View {
    @MainActor func render() -> PlatformImage? {
        let renderer = ImageRenderer(content: self)
        #if os(macOS)
        return renderer.nsImage
        #else
        return renderer.uiImage
        #endif
    }
}
