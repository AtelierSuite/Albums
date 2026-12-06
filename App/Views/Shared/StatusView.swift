import SwiftUI

struct StatusView: View {

    var type: StatusType
    var title: StatusTitle
    var message: StatusTitle?
    var currentCount: Int?
    var totalCount: Int?

    enum StatusType {
        case inProgress
        case success
        case error
    }

    enum StatusTitle {
        // Photos table
        case duplicatesScanningComputingHashes
        case duplicatesScanningComparing
        case intelligentSortBuildingModels
        case intelligentSortAnalyzing
        case intelligentSortMatching

        // Import table
        case importImporting
        case importCompleted(count: Int)

        // More table
        case backupExporting
        case backupExportCompleted
        case backupRestoring
        case backupRestoreCompleted(count: Int)
        case backupRestoreError

        // Custom (for dynamic strings like error messages)
        case custom(LocalizedStringKey, tableName: String? = nil)

        var text: Text {
            switch self {
            case .duplicatesScanningComputingHashes:
                Text("Duplicates.Scanning.ComputingHashes", tableName: "Photos")
            case .duplicatesScanningComparing:
                Text("Duplicates.Scanning.Comparing", tableName: "Photos")
            case .intelligentSortBuildingModels:
                Text("Sort.BuildingModels", tableName: "Photos")
            case .intelligentSortAnalyzing:
                Text("Sort.Analyzing", tableName: "Photos")
            case .intelligentSortMatching:
                Text("Sort.Matching", tableName: "Photos")
            case .importImporting:
                Text("Import.Importing", tableName: "Import")
            case .importCompleted(let count):
                Text("Import.Completed.Text.\(count)", tableName: "Import")
            case .backupExporting:
                Text("Backup.Exporting", tableName: "More")
            case .backupExportCompleted:
                Text("Backup.Export.Completed", tableName: "More")
            case .backupRestoring:
                Text("Backup.Restoring", tableName: "More")
            case .backupRestoreCompleted(let count):
                Text("Backup.Restore.Completed.Text.\(count)", tableName: "More")
            case .backupRestoreError:
                Text("Backup.Restore.Error", tableName: "More")
            case .custom(let key, let tableName):
                Text(key, tableName: tableName)
            }
        }
    }

    var body: some View {
        VStack(alignment: .center, spacing: 20.0) {
            Spacer()
            switch type {
            case .inProgress:
                if let currentCount, let totalCount, totalCount > 0 {
                    VStack(alignment: .center, spacing: 16.0) {
                        title.text
                            .bold()
                            .frame(maxWidth: .infinity)
                        ProgressView(value: Float(currentCount), total: Float(totalCount))
                            .progressViewStyle(.linear)
                        Text("\(currentCount)/\(totalCount)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                } else {
                    VStack(alignment: .center, spacing: 16.0) {
                        ProgressView()
                            .macSpinnerSize()
                            .progressViewStyle(.circular)
                        title.text
                            .bold()
                            .frame(maxWidth: .infinity)
                    }
                }
            case .success:
                VStack(alignment: .center, spacing: 16.0) {
                    Image(systemName: "checkmark.circle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64.0, height: 64.0)
                        .symbolRenderingMode(.multicolor)
                    title.text
                        .bold()
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    if let message {
                        message.text
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }
            case .error:
                VStack(alignment: .center, spacing: 16.0) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64.0, height: 64.0)
                        .symbolRenderingMode(.multicolor)
                    title.text
                        .bold()
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    if let message {
                        message.text
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            Spacer()
        }
        .padding(20.0)
        .frame(maxWidth: .infinity)
    }
}
