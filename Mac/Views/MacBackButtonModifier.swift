import SwiftUI

struct MacBackButtonModifier: ViewModifier {

    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button(MacText.string("Menu.Back"), systemImage: "chevron.backward") {
                        dismiss()
                    }
                    .keyboardShortcut("[", modifiers: .command)
                }
            }
    }
}
