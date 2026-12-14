import Engine
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct IntelligentSortResultsView: View {

    @Environment(\.dismiss) var dismiss

    var sortManager: IntelligentSortManager

    @State private var isConfirmingMove: Bool = false
    @State private var openedGroupID: String?

    private var hasSelections: Bool {
        sortManager.suggestions.contains { $0.selectedAlbumID != nil }
    }

    var body: some View {
        Group {
            if sortManager.targetAlbumCount == 0 {
                ContentUnavailableView {
                    Label(String(localized: "Sort.NoTargets", table: "Photos"),
                          systemImage: "rectangle.stack.badge.xmark")
                } description: {
                    Text("Sort.NoTargets.Message", tableName: "Photos")
                }
            } else if sortManager.suggestions.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "Sort.NoPics", table: "Photos"),
                          systemImage: "photo.on.rectangle")
                } description: {
                    Text("Sort.NoPics.Message", tableName: "Photos")
                }
            } else {
                resultsList
            }
        }
    }

    private var resultsList: some View {
        List {
            ForEach(sortManager.suggestionGroups) { group in
                groupSection(group)
            }
            if let needsReview = sortManager.needsReview {
                groupSection(needsReview)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationDestination(item: $openedGroupID) { groupID in
            if let group = sortManager.group(withID: groupID) {
                SuggestionGridView(group: group, dataActor: sortManager.dataActor)
            }
        }
        .toolbar {
            ToolbarItem(placement: .sheetTrailing) {
                Button(role: .confirm) {
                    isConfirmingMove = true
                }
                .accessibilityLabel(
                    Text("Sort.MovePics.\(sortManager.pendingMoveCount)", tableName: "Photos")
                )
                .disabled(sortManager.pendingMoveCount == 0)
            }
            ToolbarItem(placement: .sheetBottom) {
                Menu {
                    Button(String(localized: "Sort.Accept.Strong", table: "Photos"),
                           systemImage: "checkmark.seal.fill") {
                        accept(atLeast: .strong)
                    }
                    Button(String(localized: "Sort.Accept.Likely", table: "Photos"),
                           systemImage: "checkmark.circle") {
                        accept(atLeast: .likely)
                    }
                    Button(String(localized: "Sort.Accept.All", table: "Photos"),
                           systemImage: "checkmark.circle.badge.questionmark") {
                        accept(atLeast: .weak)
                    }
                } label: {
                    Text("Sort.Accept", tableName: "Photos")
                }
            }
            #if os(macOS)
            ToolbarItem(placement: .destructiveAction) {
                Button(String(localized: "Sort.DeselectAll", table: "Photos"), role: .destructive) {
                    withAnimation(.smooth.speed(2.0)) {
                        sortManager.deselectAll()
                    }
                }
                .disabled(!hasSelections)
            }
            #else
            ToolbarSpacer(.fixed, placement: .sheetBottom)
            ToolbarItem(placement: .sheetBottom) {
                Button(String(localized: "Sort.DeselectAll", table: "Photos"), role: .destructive) {
                    withAnimation(.smooth.speed(2.0)) {
                        sortManager.deselectAll()
                    }
                }
                .disabled(!hasSelections)
            }
            #endif
        }
        .alert(
            String(
                localized: """
                Sort.MoveConfirmation.\
                \(sortManager.pendingMoveCount)-\(sortManager.pendingDestinationCount)
                """,
                table: "Photos"
            ),
            isPresented: $isConfirmingMove
        ) {
            Button("Shared.Yes") {
                Task {
                    await sortManager.commit()
                    let moves = sortManager.committedMoves
                    let collectionID = sortManager.collectionID
                    let message = await IntelligentSortManager.moveSummaryMessage(
                        for: moves, collectionID: collectionID
                    )
                    ToastManager.shared.show(ToastItem(
                        message: message,
                        undo: moves.isEmpty ? nil : {
                            await IntelligentSortManager.revert(moves, collectionID: collectionID)
                        }
                    ))
                    dismiss()
                }
            }
            Button("Shared.No", role: .cancel) {}
        }
    }

    private func accept(atLeast confidence: SortConfidence) {
        withAnimation(.smooth.speed(2.0)) {
            sortManager.acceptMatches(atLeast: confidence)
        }
    }

    private func groupSection(_ group: SuggestionGroup) -> some View {
        Section {
            SuggestionCarousel(group: group, dataActor: sortManager.dataActor) {
                openedGroupID = group.id
            }
            Button {
                openedGroupID = group.id
            } label: {
                HStack {
                    Text("Sort.ShowAll.\(group.items.count)", tableName: "Photos")
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if group.albumName != nil, group.items.selectedCount < group.items.selectableCount {
                Button(String(localized: "Sort.AcceptAllInGroup", table: "Photos")) {
                    withAnimation(.smooth.speed(2.0)) {
                        group.items.setAllSelected(true)
                    }
                }
                .tint(.accent)
            }
            if group.items.selectedCount > 0 {
                Button(String(localized: "Sort.DeselectAllInGroup", table: "Photos")) {
                    withAnimation(.smooth.speed(2.0)) {
                        group.items.setAllSelected(false)
                    }
                }
                .tint(.secondary)
            }
        } header: {
            HStack {
                if let albumName = group.albumName {
                    Text(verbatim: albumName)
                } else {
                    Text("Sort.NeedsReview", tableName: "Photos")
                }
                Spacer()
                GroupSelectionCount(items: group.items)
            }
            .textCase(nil)
        }
    }
}

// MARK: - Group Selection

@MainActor
extension Array where Element == EntitySuggestion {
    var selectedCount: Int {
        reduce(0) { $0 + ($1.selectedAlbumID != nil ? 1 : 0) }
    }

    var selectableCount: Int {
        reduce(0) { $0 + ($1.topMatch == nil ? 0 : 1) }
    }

    func setAllSelected(_ isSelected: Bool) {
        for item in self {
            item.selectedAlbumID = isSelected ? item.topMatch?.albumID : nil
        }
    }
}

struct GroupSelectionCount: View {

    let items: [EntitySuggestion]

    var body: some View {
        let selected = items.selectedCount
        Group {
            if selected > 0 {
                Text("Sort.SelectedCount.\(selected)-\(items.count)", tableName: "Photos")
            } else {
                Text("Duplicates.GroupCount.\(items.count)", tableName: "Photos")
            }
        }
        .monospacedDigit()
        .contentTransition(.numericText())
    }
}

// MARK: - Suggestion Carousel

struct SuggestionCarousel: View {

    let group: SuggestionGroup
    let dataActor: DataActor
    let onShowAll: () -> Void

    private static let previewLimit = 12
    private static let cardWidth: CGFloat = 120.0

    var body: some View {
        let preview = group.items.prefix(Self.previewLimit)
        let remaining = group.items.count - preview.count
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12.0) {
                ForEach(preview) { suggestion in
                    SuggestionCard(suggestion: suggestion, dataActor: dataActor)
                        .frame(width: Self.cardWidth)
                }
                if remaining > 0 {
                    Button(action: onShowAll) {
                        RoundedRectangle(cornerRadius: 10.0)
                            .fill(.primary.opacity(0.06))
                            .frame(width: Self.cardWidth, height: Self.cardWidth)
                            .overlay {
                                VStack(spacing: 4.0) {
                                    Text(verbatim: "+\(remaining.formatted())")
                                        .font(.title3.bold())
                                        .monospacedDigit()
                                    Image(systemName: "square.grid.3x3")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4.0)
            .padding(.horizontal, 18.0)
        }
        .listRowInsets(EdgeInsets(top: 14.0, leading: 0, bottom: 14.0, trailing: 0))
    }
}
