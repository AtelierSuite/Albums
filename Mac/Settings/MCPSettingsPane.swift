import AppKit
import SwiftUI

struct MCPSettingsPane: View {

    @Environment(MCPServerManager.self) private var mcpServer
    @State private var copiedConfig = false

    var body: some View {
        @Bindable var mcpServer = mcpServer
        SettingsForm {
            SettingsRow(MacText.string("Settings.MCP")) {
                VStack(alignment: .leading, spacing: 6.0) {
                    Toggle(MacText.string("Settings.MCP.Enable"), isOn: $mcpServer.isEnabled)
                    Toggle(MacText.string("Settings.MCP.ReadOnly"), isOn: $mcpServer.isReadOnly)
                        .disabled(!mcpServer.isEnabled)
                    SettingsNote(text: MacText.string("Settings.MCP.Description"))
                }
            }
            if mcpServer.isRunning {
                SettingsRow(MacText.string("Settings.MCP.Endpoint")) {
                    Text(verbatim: mcpServer.endpointURLString)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                }
                SettingsRow(MacText.string("Settings.MCP.Configuration")) {
                    HStack(spacing: 8.0) {
                        Button(copiedConfig ? MacText.string("Settings.MCP.Copied") : MacText.string("Settings.MCP.CopyConfig")) {
                            copyConfig()
                        }
                        Button(MacText.string("Settings.MCP.RegenerateToken")) {
                            mcpServer.regenerateToken()
                        }
                    }
                }
            }
            if let error = mcpServer.lastError {
                SettingsRow("") {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 360.0, alignment: .leading)
                }
            }
            SettingsRow(MacText.string("Settings.MCP.ImportFolders")) {
                VStack(alignment: .leading, spacing: 8.0) {
                    if !mcpServer.authorizedFolders.isEmpty {
                        VStack(alignment: .leading, spacing: 4.0) {
                            ForEach(mcpServer.authorizedFolders) { folder in
                                HStack(spacing: 8.0) {
                                    Text(folder.path)
                                        .font(.callout.monospaced())
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 4.0)
                                    Button(role: .destructive) {
                                        mcpServer.removeAuthorizedFolder(folder)
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(String(format: MacText.string("Settings.MCP.RemoveFolder"), folder.path))
                                }
                            }
                        }
                        .padding(8.0)
                        .frame(maxWidth: 360.0, alignment: .leading)
                        .background(.fill.quinary, in: .rect(cornerRadius: 6.0))
                    }
                    Button(MacText.string("Settings.MCP.AddFolder")) {
                        pickImportFolder()
                    }
                    SettingsNote(text: MacText.string("Settings.MCP.ImportFolders.Note"))
                }
            }
        }
    }

    private func copyConfig() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(mcpServer.clientConfigJSON, forType: .string)
        copiedConfig = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copiedConfig = false
        }
    }

    private func pickImportFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = MacText.string("Settings.MCP.Authorize")
        if panel.runModal() == .OK, let url = panel.url {
            mcpServer.addAuthorizedFolder(url)
        }
    }
}
