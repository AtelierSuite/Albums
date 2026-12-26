import Engine
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct DuplicateScanView: View {

    @Environment(\.dismiss) var dismiss

    var scanScope: DuplicateScanManager.ScanScope
    var collectionID: String?

    @AppStorage("DuplicatesAutoSelectCriterion") var autoSelectCriterion: DuplicateAutoSelectCriterion = .none
    @AppStorage("DuplicatesAutoSelectPrefersProtected") var autoSelectPrefersProtected: Bool = true

    @State var scanManager: DuplicateScanManager

    init(scanScope: DuplicateScanManager.ScanScope, collectionID: String? = nil) {
        self.scanScope = scanScope
        self.collectionID = collectionID
        self._scanManager = State(initialValue: DuplicateScanManager(collectionID: collectionID))
    }

    var body: some View {
        NavigationStack {
            Group {
                if scanManager.isScanning {
                    DuplicateScanProgressView(isComputingHashes: scanManager.scanPhase == .computingHashes,
                                              progress: scanManager.scanProgress,
                                              total: scanManager.scanTotal)
                } else if scanManager.scanPhase == .done {
                    DuplicateResultsView(scanManager: scanManager)
                } else {
                    DuplicateScanConfigForm(threshold: $scanManager.hammingThreshold,
                                            preferProtectedTitle: "Duplicates.AutoSelect.PreferPinned")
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
                                await scanManager.scan(scope: scanScope, autoSelect: autoSelectOptions)
                            }
                        } label: {
                            Label(
                                String(localized: "Duplicates.StartScan", table: "Photos"),
                                systemImage: "arrow.right"
                            )
                        }
                        .accessibilityIdentifier("startDuplicateScan")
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
#if DEBUG
        .task {
            if ScreenshotSeeder.isActive && ScreenshotSeeder.findsDuplicates {
                await scanManager.scan(scope: scanScope, autoSelect: autoSelectOptions)
            }
        }
#endif
    }

    private var autoSelectOptions: DuplicateAutoSelectOptions {
        DuplicateAutoSelectOptions(criterion: autoSelectCriterion, prefersProtected: autoSelectPrefersProtected)
    }
}
