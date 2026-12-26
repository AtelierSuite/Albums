import SwiftUI

extension View {
    @ViewBuilder
    func phonePresentationDetents(_ detents: Set<PresentationDetent>) -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            self.presentationDetents(detents)
        } else {
            self
        }
    }
}
