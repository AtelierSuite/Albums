import SwiftUI

struct ExportCompletionView: View {

    let title: StatusView.StatusTitle
    let isError: Bool
    let message: StatusView.StatusTitle?
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .center, spacing: 16.0) {
            StatusView(type: isError ? .error : .success, title: title, message: message)
            Button {
                onDismiss()
            } label: {
                Text("Shared.OK").bold()
            }
            .tint(.accent)
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.extraLarge)
            .buttonSizing(.flexible)
        }
    }
}
