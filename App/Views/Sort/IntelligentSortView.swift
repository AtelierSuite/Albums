import Engine
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct IntelligentSortView: View {

    @Environment(\.dismiss) var dismiss

    var scope: IntelligentSortManager.SortScope
    var collectionID: String?

    @State var sortManager: IntelligentSortManager

    init(scope: IntelligentSortManager.SortScope, collectionID: String? = nil) {
        self.scope = scope
        self.collectionID = collectionID
        self._sortManager = State(initialValue: IntelligentSortManager(collectionID: collectionID))
    }

    var body: some View {
        NavigationStack {
            Group {
                if sortManager.isRunning {
                    runProgressContent
                } else if sortManager.isCommitting {
                    StatusView(type: .inProgress, title: .intelligentSortMoving)
                } else if sortManager.phase == .done {
                    IntelligentSortResultsView(sortManager: sortManager)
                } else {
                    configContent
                }
            }
            .navigationTitle(Text("Sort.Title", tableName: "Photos"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .sheetLeading) {
                    if sortManager.isRunning {
                        Button(role: .cancel) {
                            sortManager.cancel()
                        }
                    } else if !sortManager.isCommitting {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .sheetTrailing) {
                    if !sortManager.isRunning && sortManager.phase == .idle {
                        Button {
                            sortManager.start(scope: scope)
                        } label: {
                            Label(
                                String(localized: "Sort.Start", table: "Photos"),
                                systemImage: "arrow.right"
                            )
                        }
                    }
                }
            }
        }
        .phonePresentationDetents([.medium, .large])
        .interactiveDismissDisabled(sortManager.isRunning || sortManager.isCommitting)
        .onChange(of: sortManager.isRunning) { _, isRunning in
            UIApplication.shared.isIdleTimerDisabled = isRunning
        }
        .onDisappear {
            sortManager.cancel()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var configContent: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8.0) {
                    Text("Sort.Strictness", tableName: "Photos")
                    Slider(value: $sortManager.looseness, in: 0...1)
                        .tint(.accent)
                    HStack {
                        Text("Sort.Strictness.Strict", tableName: "Photos")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Sort.Strictness.Loose", tableName: "Photos")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Sort.Settings", tableName: "Photos")
            } footer: {
                Text("Sort.Explanation", tableName: "Photos")
            }
        }
        .formStyle(.grouped)
    }

    private var runProgressContent: some View {
        VStack(alignment: .center, spacing: 16.0) {
            Spacer()
            if let step = sortManager.phase.step {
                Text("Sort.Step.\(step)-\(IntelligentSortManager.SortPhase.stepCount)", tableName: "Photos")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            phaseTitle
                .bold()
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            if sortManager.total > 0 {
                ProgressView(value: Double(min(sortManager.progress, sortManager.total)),
                             total: Double(sortManager.total))
                    .progressViewStyle(.linear)
                HStack {
                    Text(verbatim: "\(sortManager.progress.formatted()) / \(sortManager.total.formatted())")
                        .monospacedDigit()
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1.0)) { context in
                        if let remaining = remainingTime(at: context.date) {
                            Text("Sort.TimeRemaining.\(remaining)", tableName: "Photos")
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .macSpinnerSize()
                    .progressViewStyle(.circular)
            }
            Spacer()
        }
        .padding(20.0)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var phaseTitle: some View {
        switch sortManager.phase {
        case .preparing: Text("Sort.Preparing", tableName: "Photos")
        case .analyzingPics: Text("Sort.Analyzing", tableName: "Photos")
        case .matching: Text("Sort.Matching", tableName: "Photos")
        default: Text("Sort.BuildingModels", tableName: "Photos")
        }
    }

    private func remainingTime(at date: Date) -> String? {
        let progress = sortManager.progress
        let total = sortManager.total
        let elapsed = date.timeIntervalSince(sortManager.phaseStartedAt)
        guard progress >= 5, progress < total, elapsed >= 3.0 else { return nil }
        let seconds = elapsed / Double(progress) * Double(total - progress)
        guard seconds >= 5.0 else { return nil }
        let rounded = seconds < 60.0 ? (seconds / 5.0).rounded(.up) * 5.0 : (seconds / 60.0).rounded(.up) * 60.0
        return Duration.seconds(rounded).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)
        )
    }
}
