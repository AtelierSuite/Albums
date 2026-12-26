import Engine
import Photos
import SwiftUI

struct PhotosDuplicateScanView: View {

    @Environment(\.dismiss) var dismiss

    @AppStorage("DuplicatesAutoSelectCriterion") var autoSelectCriterion: DuplicateAutoSelectCriterion = .none
    @AppStorage("DuplicatesAutoSelectPrefersProtected") var autoSelectPrefersProtected: Bool = true

    @State var scanManager = PhotosDuplicateScanManager()

    let collection: PHAssetCollection

    var body: some View {
        NavigationStack {
            Group {
                if scanManager.isScanning {
                    DuplicateScanProgressView(isComputingHashes: scanManager.scanPhase == .computingHashes,
                                              progress: scanManager.scanProgress,
                                              total: scanManager.scanTotal)
                } else if scanManager.scanPhase == .done {
                    PhotosDuplicateResultsView(scanManager: scanManager)
                } else {
                    DuplicateScanConfigForm(threshold: $scanManager.hammingThreshold,
                                            preferProtectedTitle: "Duplicates.AutoSelect.PreferFavorites")
                }
            }
            .navigationTitle("ViewTitle.DuplicateChecker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .sheetLeading) {
                    if !scanManager.isScanning {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .sheetTrailing) {
                    if !scanManager.isScanning && scanManager.scanPhase == .idle {
                        Button {
                            Task {
                                await scanManager.scan(in: collection, autoSelect: autoSelectOptions)
                            }
                        } label: {
                            Label(
                                String(localized: "Duplicates.StartScan", table: "Photos"),
                                systemImage: "arrow.right"
                            )
                        }
                    }
                }
            }
        }
        .phonePresentationDetents([.medium, .large])
        .interactiveDismissDisabled(scanManager.isScanning)
        .onChange(of: scanManager.isScanning) { _, isScanning in
            UIApplication.shared.isIdleTimerDisabled = isScanning
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var autoSelectOptions: DuplicateAutoSelectOptions {
        DuplicateAutoSelectOptions(criterion: autoSelectCriterion, prefersProtected: autoSelectPrefersProtected)
    }
}
