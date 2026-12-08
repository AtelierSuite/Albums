import SwiftUI

struct DeferredOverlayModifier<Layer: View>: ViewModifier {

    @ViewBuilder var layer: () -> Layer

    @State private var isActive: Bool = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isActive {
                    layer()
                }
            }
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                isActive = true
            }
    }
}
