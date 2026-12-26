import SwiftUI

struct SectionHeader<Content: View>: View {

    var title: String
    var count: Int
    @ViewBuilder var trailingViews: () -> Content

    init(
        title: String, count: Int
    ) where Content == EmptyView {
        self.title = title
        self.count = count
        self.trailingViews = { EmptyView() }
    }

    init(
        title: String, count: Int,
        @ViewBuilder trailingViews: @escaping () -> Content
    ) {
        self.title = title
        self.count = count
        self.trailingViews = trailingViews
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16.0) {
            HStack(alignment: .center, spacing: 8.0) {
                Text(title)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.primary)
                    .textCase(nil)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .allowsTightening(true)
                if count != 0 {
                    Text("(\(count))")
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if Content.self != EmptyView.self {
#if os(macOS)
                Menu {
                    trailingViews()
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .imageScale(.large)
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .fixedSize()
                .focusEffectDisabled()
                .accessibilityIdentifier("sectionMenu")
#else
                Menu {
                    trailingViews()
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 18.0, height: 18.0, alignment: .center)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .accessibilityIdentifier("sectionMenu")
#endif
            }
        }
    }
}
