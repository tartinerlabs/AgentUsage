//
//  DataAccessSettingsPane.swift
//  AgentUsage
//

#if os(macOS)
import AgentUsageKit
import SwiftUI

/// The sandbox folder grant that lets the app read each CLI's local logs.
struct DataAccessSettingsPane: View {
    @Environment(UsageViewModel.self) private var viewModel
    @State private var folderAccess = SandboxFolderAccessService.shared

    private var needsAccess: Bool { !folderAccess.hasAnyAccess }

    var body: some View {
        Form {
            Section {
                LabeledContent("Access") {
                    // Not pace, so no green/orange/red: a secondary symbol of
                    // its own, and primary words.
                    Label {
                        Text(statusText)
                            .foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: needsAccess ? "folder.badge.questionmark" : "folder")
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button("Check Again") {
                        refreshAfterAccessChange()
                    }
                    Spacer()
                    Button("Open Privacy Settings…") {
                        folderAccess.requestFullAccess()
                    }
                    // Prominent only while it is the thing to do.
                    if needsAccess {
                        Button("Choose Home Folder…", action: chooseHomeFolder)
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Change Home Folder…", action: chooseHomeFolder)
                    }
                }
            } footer: {
                Text(
                    "\(Constants.appDisplayName) runs sandboxed, so macOS blocks reads from the folders where each "
                        + "tool keeps its logs. Grant your home folder, or use Full Disk Access in Privacy & Security instead."
                )
            }

            Section("Reads") {
                ForEach(readableProviders) { provider in
                    LabeledContent {
                        Text(displayPath(folderAccess.defaultDirectory(for: provider)))
                            .font(.callout.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    } label: {
                        Label(provider)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Grantable providers the app ships. Unshipped ones keep their legacy
    /// bookmark handling in `SandboxFolderAccessService` but are not mentioned here.
    private var readableProviders: [Provider] {
        SandboxFolderAccessService.shippedGrantableProviders
    }

    private var statusText: String {
        if folderAccess.hasFullAccess {
            "Full Disk Access enabled"
        } else if folderAccess.hasHomeFolderAccess {
            "Home folder access saved"
        } else if folderAccess.hasAnyAccess {
            "Saved folder access available"
        } else {
            "Access needed"
        }
    }

    /// The real home directory shown as `~`. `abbreviatingWithTildeInPath`
    /// would use the sandbox container instead.
    private func displayPath(_ url: URL) -> String {
        let home = Constants.realHomeDirectory.path
        let path = url.path
        guard path.hasPrefix(home) else { return path }
        return "~" + path.dropFirst(home.count)
    }

    private func chooseHomeFolder() {
        if folderAccess.requestHomeFolderAccess() {
            NotificationCenter.default.post(name: .localDataAccessGranted, object: nil)
            Task { _ = await viewModel.refresh(force: true) }
        }
    }

    private func refreshAfterAccessChange() {
        folderAccess.refreshAccessStatus()
        if folderAccess.hasAnyAccess {
            NotificationCenter.default.post(name: .localDataAccessGranted, object: nil)
            Task { _ = await viewModel.refresh(force: true) }
        }
    }
}
#endif
