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
        case duplicatesScanningComputingHashes
        case duplicatesScanningComparing
        case intelligentSortMoving

        case importImporting
        case importCompleted(count: Int)

        case backupExporting
        case backupExportCompleted
        case backupRestoring
        case backupRestoreCompleted(count: Int)
        case backupRestoreError

        case custom(LocalizedStringKey, tableName: String? = nil)

        var text: Text {
            switch self {
            case .duplicatesScanningComputingHashes:
                Text("Duplicates.Scanning.ComputingHashes", tableName: "Photos")
            case .duplicatesScanningComparing:
                Text("Duplicates.Scanning.Comparing", tableName: "Photos")
            case .intelligentSortMoving:
                Text("Sort.Moving", tableName: "Photos")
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
            case .success, .error:
                VStack(alignment: .center, spacing: 16.0) {
                    Image(systemName: type == .error ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64.0, height: 64.0)
                        .symbolRenderingMode(.multicolor)
                    title.text
                        .bold()
                        .foregroundStyle(type == .error ? Color.red : Color.primary)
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
