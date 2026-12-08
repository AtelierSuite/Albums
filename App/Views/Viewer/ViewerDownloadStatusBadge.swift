import SwiftUI

struct ViewerDownloadStatusBadge: View {

    var isDownloading: Bool
    var progress: Double?
    var didFail: Bool

    @State private var isFailurePopoverPresented: Bool = false

    var body: some View {
        if didFail {
            Button {
                isFailurePopoverPresented = true
            } label: {
                Image(systemName: "exclamationmark.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .orange)
                    .frame(width: 20.0, height: 20.0)
                    .shadow(color: .black.opacity(0.4), radius: 2.0)
                    .padding(8.0)
            }
            .buttonStyle(.plain)
            .transition(.opacity)
            .popover(isPresented: $isFailurePopoverPresented) {
                VStack(alignment: .leading, spacing: 8.0) {
                    Label("Shared.OriginalUnavailable.Title", systemImage: "exclamationmark.circle")
                        .font(.headline)
                    Text("Shared.OriginalUnavailable.Description")
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 260.0, alignment: .leading)
                .padding()
                .presentationCompactAdaptation(.popover)
            }
        } else if isDownloading {
            Group {
                if let progress {
                    ZStack {
                        Circle()
                            .stroke(.white.opacity(0.35), lineWidth: 2.5)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .animation(.smooth, value: progress)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
            }
            .frame(width: 20.0, height: 20.0)
            .shadow(color: .black.opacity(0.4), radius: 2.0)
            .padding(8.0)
            .transition(.opacity)
        }
    }
}
