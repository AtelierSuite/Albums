import Engine
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct IntelligentSortResultsView: View {

    @Environment(\.dismiss) var dismiss

    var sortManager: IntelligentSortManager

    @State private var isConfirmingMove: Bool = false
    #if os(macOS)
    @State private var selectedGroupID: String?
    #else
    @State private var openedGroupID: String?
    #endif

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
                resultsContent
            }
        }
    }

    private var resultsContent: some View {
        resultsBody
        .toolbar {
            ToolbarItem(placement: .sheetTrailing) {
                #if os(macOS)
                Button(String(localized: "Sort.MovePics.\(sortManager.pendingMoveCount)", table: "Photos")) {
                    isConfirmingMove = true
                }
                .keyboardShortcut(.defaultAction)
                .disabled(sortManager.pendingMoveCount == 0)
                #else
                Button(role: .confirm) {
                    isConfirmingMove = true
                }
                .accessibilityLabel(
                    Text("Sort.MovePics.\(sortManager.pendingMoveCount)", tableName: "Photos")
                )
                .disabled(sortManager.pendingMoveCount == 0)
                #endif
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

    #if os(macOS)
    private var selectedGroup: SuggestionGroup? {
        if let selectedGroupID, let group = sortManager.group(withID: selectedGroupID) {
            return group
        }
        return sortManager.suggestionGroups.first ?? sortManager.needsReview
    }

    private var resultsBody: some View {
        HSplitView {
            List(selection: $selectedGroupID) {
                if !sortManager.suggestionGroups.isEmpty {
                    Section {
                        ForEach(sortManager.suggestionGroups) { group in
                            macSidebarRow(for: group)
                                .tag(group.id)
                        }
                    }
                }
                if let needsReview = sortManager.needsReview {
                    Section {
                        macSidebarRow(for: needsReview)
                            .tag(needsReview.id)
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(minWidth: 180.0, idealWidth: 220.0, maxWidth: 300.0)

            Group {
                if let group = selectedGroup {
                    macGroupDetail(group)
                } else {
                    Color.clear
                }
            }
            .frame(minWidth: 320.0, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if selectedGroupID == nil {
                selectedGroupID = sortManager.suggestionGroups.first?.id ?? sortManager.needsReview?.id
            }
        }
    }

    private func macSidebarRow(for group: SuggestionGroup) -> some View {
        let selected = group.items.selectedCount
        let total = group.items.count
        return Label {
            if let albumName = group.albumName {
                Text(verbatim: albumName)
                    .lineLimit(1)
            } else {
                Text("Sort.NeedsReview", tableName: "Photos")
                    .lineLimit(1)
            }
        } icon: {
            Image(systemName: group.albumName != nil ? "rectangle.stack" : "questionmark.circle")
                .foregroundStyle(group.albumName != nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
        }
        .badge(Text(verbatim: selected > 0 ? "\(selected)/\(total)" : "\(total)"))
    }

    private func macGroupDetail(_ group: SuggestionGroup) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12.0) {
                VStack(alignment: .leading, spacing: 2.0) {
                    if let albumName = group.albumName {
                        Text(verbatim: albumName)
                            .font(.headline)
                    } else {
                        Text("Sort.NeedsReview", tableName: "Photos")
                            .font(.headline)
                    }
                    GroupSelectionCount(items: group.items)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if group.albumName != nil {
                    Button(String(localized: "Sort.AcceptAllInGroup", table: "Photos")) {
                        withAnimation(.smooth.speed(2.0)) {
                            group.items.setAllSelected(true)
                        }
                    }
                    .controlSize(.small)
                    .disabled(group.items.selectedCount >= group.items.selectableCount)
                }
                Button(String(localized: "Sort.DeselectAllInGroup", table: "Photos")) {
                    withAnimation(.smooth.speed(2.0)) {
                        group.items.setAllSelected(false)
                    }
                }
                .controlSize(.small)
                .disabled(group.items.selectedCount == 0)
            }
            .padding(.horizontal, 16.0)
            .padding(.vertical, 10.0)

            Divider()

            ScrollView(.vertical) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 112.0, maximum: 150.0), spacing: 14.0)],
                    alignment: .leading,
                    spacing: 16.0
                ) {
                    ForEach(group.items) { suggestion in
                        SuggestionCard(suggestion: suggestion, dataActor: sortManager.dataActor)
                    }
                }
                .padding(16.0)
            }
            .id(group.id)
        }
    }
    #else
    private var resultsBody: some View {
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
    }
    #endif

    private func accept(atLeast confidence: SortConfidence) {
        withAnimation(.smooth.speed(2.0)) {
            sortManager.acceptMatches(atLeast: confidence)
        }
    }

    #if !os(macOS)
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
    #endif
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
