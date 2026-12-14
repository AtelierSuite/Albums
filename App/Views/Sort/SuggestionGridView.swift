import Engine
import SwiftUI

struct SuggestionGridView: View {

    let group: SuggestionGroup
    let dataActor: DataActor

    var body: some View {
        ScrollView(.vertical) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100.0, maximum: 160.0), spacing: 12.0)],
                      alignment: .leading, spacing: 16.0) {
                ForEach(group.items) { suggestion in
                    SuggestionCard(suggestion: suggestion, dataActor: dataActor)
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
                    Button(String(localized: "Sort.AcceptAllInGroup", table: "Photos")) {
                        withAnimation(.smooth.speed(2.0)) {
                            group.items.setAllSelected(true)
                        }
                    }
                    .disabled(group.items.selectedCount >= group.items.selectableCount)
                }
            }
            #if os(macOS)
            ToolbarItem(placement: .destructiveAction) {
                Button(String(localized: "Sort.DeselectAllInGroup", table: "Photos"), role: .destructive) {
                    withAnimation(.smooth.speed(2.0)) {
                        group.items.setAllSelected(false)
                    }
                }
                .disabled(group.items.selectedCount == 0)
            }
            #else
            if group.albumName != nil {
                ToolbarSpacer(.fixed, placement: .sheetBottom)
            }
            ToolbarItem(placement: .sheetBottom) {
                Button(String(localized: "Sort.DeselectAllInGroup", table: "Photos"), role: .destructive) {
                    withAnimation(.smooth.speed(2.0)) {
                        group.items.setAllSelected(false)
                    }
                }
                .disabled(group.items.selectedCount == 0)
            }
            #endif
        }
    }
}
