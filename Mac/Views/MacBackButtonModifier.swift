import SwiftUI

struct MacBackButtonModifier: ViewModifier {

    @Environment(\.dismiss) private var dismiss
    @State private var page = SwipeBackPage()

    func body(content: Content) -> some View {
        content
            .environment(\.swipeBackPage, page)
            .background {
                SwipeBackAnchor { page.view = $0 }
            }
            .onAppear {
                let dismiss = dismiss
                page.goBack = { dismiss() }
                SwipeBackCoordinator.shared.pageDidAppear(page)
            }
            .onDisappear {
                SwipeBackCoordinator.shared.pageDidDisappear(page)
            }
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button(MacText.string("Menu.Back"), systemImage: "chevron.backward") {
                        SwipeBackCoordinator.shared.prepareForBack(from: page)
                        dismiss()
                    }
                    .keyboardShortcut("[", modifiers: .command)
                }
            }
    }
}
