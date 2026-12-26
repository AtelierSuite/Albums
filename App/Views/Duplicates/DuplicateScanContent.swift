import Engine
import SwiftUI

struct DuplicateScanConfigForm: View {

    @AppStorage("DuplicatesAutoSelectCriterion") var autoSelectCriterion: DuplicateAutoSelectCriterion = .none
    @AppStorage("DuplicatesAutoSelectPrefersProtected") var autoSelectPrefersProtected: Bool = true

    @Binding var threshold: Double
    let preferProtectedTitle: LocalizedStringKey

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8.0) {
                    Text("Duplicates.Sensitivity", tableName: "Photos")
                    Slider(value: $threshold, in: 1...15) {
                        Text("Duplicates.Sensitivity", tableName: "Photos")
                    }
                    .labelsHidden()
                    .tint(.accent)
                    HStack {
                        Text("Duplicates.Sensitivity.Strict", tableName: "Photos")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Duplicates.Sensitivity.Loose", tableName: "Photos")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Duplicates.Settings", tableName: "Photos")
            }
            Section {
                Picker(selection: $autoSelectCriterion) {
                    ForEach(DuplicateAutoSelectCriterion.allCases) { criterion in
                        Text(criterion.titleKey)
                            .tag(criterion)
                    }
                } label: {
                    Text("Duplicates.AutoSelect.Rule", tableName: "Photos")
                }
                .accessibilityIdentifier("duplicateAutoSelectRule")
                if autoSelectCriterion != .none {
                    Toggle(isOn: $autoSelectPrefersProtected) {
                        Text(preferProtectedTitle, tableName: "Photos")
                    }
                }
            } header: {
                Text("Duplicates.AutoSelect", tableName: "Photos")
            } footer: {
                if autoSelectCriterion != .none {
                    Text("Duplicates.AutoSelect.Footer", tableName: "Photos")
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct DuplicateScanProgressView: View {

    let isComputingHashes: Bool
    let progress: Int
    let total: Int

    var body: some View {
        VStack {
            if isComputingHashes {
                StatusView(type: .inProgress,
                           title: .duplicatesScanningComputingHashes,
                           currentCount: progress,
                           totalCount: total)
            } else {
                StatusView(type: .inProgress,
                           title: .duplicatesScanningComparing)
            }
        }
    }
}
