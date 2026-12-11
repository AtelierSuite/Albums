import Engine
import SwiftUI

struct SuggestionGridView: View {

    let group: SuggestionGroup
    let dataActor: DataActor

    private struct Tier: Identifiable {
        let confidence: SortConfidence
        let items: [EntitySuggestion]

        var id: Int { confidence.rank }
    }

    private let tiers: [Tier]

    init(group: SuggestionGroup, dataActor: DataActor) {
        self.group = group
        self.dataActor = dataActor
        if group.albumName == nil {
            self.tiers = [Tier(confidence: .none, items: group.items)]
        } else {
            let grouped = Dictionary(grouping: group.items) { $0.topMatch?.confidence ?? .none }
            self.tiers = [SortConfidence.strong, .likely, .weak, .none].compactMap { confidence in
                guard let items = grouped[confidence], !items.isEmpty else { return nil }
                return Tier(confidence: confidence, items: items)
            }
        }
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100.0, maximum: 160.0), spacing: 12.0)],
                      alignment: .leading, spacing: 16.0, pinnedViews: [.sectionHeaders]) {
                ForEach(tiers) { tier in
                    Section {
                        ForEach(tier.items) { suggestion in
                            SuggestionCard(suggestion: suggestion, dataActor: dataActor)
                        }
                    } header: {
                        if tiers.count > 1 {
                            tierHeader(tier)
                        }
                    }
                }
            }
            .padding(.horizontal, 16.0)
            .padding(.vertical, 12.0)
        }
        .navigationTitle(group.albumName.map { Text(verbatim: $0) }
                         ?? Text("Sort.NeedsReview", tableName: "Photos"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if group.albumName != nil {
                ToolbarItem(placement: .sheetBottom) {
                    GroupSelectionButton(items: group.items)
                }
            }
        }
    }

    private func tierHeader(_ tier: Tier) -> some View {
        HStack {
            Label(SuggestionCard.confidenceText(tier.confidence),
                  systemImage: SuggestionCard.confidenceIcon(tier.confidence))
                .foregroundStyle(SuggestionCard.confidenceColor(tier.confidence))
            Spacer()
            GroupSelectionCount(items: tier.items)
                .foregroundStyle(.secondary)
            if tier.confidence != .none {
                TierSelectionButton(items: tier.items)
            }
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12.0)
        .padding(.vertical, 8.0)
        .background(.bar, in: .capsule)
    }
}

private struct TierSelectionButton: View {

    let items: [EntitySuggestion]

    var body: some View {
        let isAllSelected = items.selectedCount >= items.selectableCount
        Button {
            withAnimation(.smooth.speed(2.0)) {
                items.setAllSelected(!isAllSelected)
            }
        } label: {
            Image(systemName: isAllSelected ? "checkmark.circle.fill" : "circle")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .foregroundStyle(isAllSelected ? Color.accentColor : .secondary)
        .accessibilityLabel(isAllSelected
                            ? Text("Sort.DeselectAllInGroup", tableName: "Photos")
                            : Text("Sort.AcceptAllInGroup", tableName: "Photos"))
    }
}
