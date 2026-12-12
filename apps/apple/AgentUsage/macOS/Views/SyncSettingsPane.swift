//
//  SyncSettingsPane.swift
//  AgentUsage
//

#if os(macOS)
import SwiftUI

/// Continuity Sync status, the device diagram, other Macs and revoke.
struct SyncSettingsPane: View {
    @Environment(UsageViewModel.self) private var viewModel
    @State private var showingRevokeSyncConfirmation = false

    var body: some View {
        Form {
            Section {
                // Status row plus the Mac, iPhone, iPad diagram.
                AppConnectionStatusView(
                    status: viewModel.appConnectionStatus,
                    networkStatus: viewModel.continuityNetworkStatus
                )
                LabeledContent("Share with iPhone and iPad") {
                    if viewModel.isRefreshingContinuitySync {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Sync Now") {
                            Task { await viewModel.refreshContinuitySync() }
                        }
                        .disabled(viewModel.appConnectionRevoked || !viewModel.hasContinuityPayload)
                    }
                }
            }

            if !viewModel.appConnectionRevoked && !viewModel.removableDeviceLedgers.isEmpty {
                Section {
                    ForEach(viewModel.removableDeviceLedgers) { ledger in
                        SyncedMacRow(ledger: ledger)
                    }
                } header: {
                    Text("Other Macs")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Macs sharing token and cost usage. Remove one that no longer runs \(Constants.appDisplayName).")
                        if viewModel.anyMacNeedsUpdate {
                            Text("To update a Mac, open the App Store on it and choose Updates. Its features fill in after it next shares.")
                        }
                        if let message = viewModel.deviceRemovalErrorMessage {
                            Text(message)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }

            Section {
                if viewModel.appConnectionRevoked {
                    Button("Resume Sync") {
                        Task { await viewModel.resumeAppConnection() }
                    }
                } else {
                    Button("Revoke Sync…", role: .destructive) {
                        showingRevokeSyncConfirmation = true
                    }
                    .disabled(viewModel.isRevokingAppConnection)
                }
            } footer: {
                if viewModel.appConnectionRevoked {
                    Text("Resume to share this Mac's usage with iPhone and iPad again.")
                } else {
                    Text(
                        "Revoking turns off Continuity Sync on this Mac and removes the latest shared update "
                            + "for iPhone and iPad."
                    )
                }
            }
        }
        .formStyle(.grouped)
        // Other Macs' receipts change while the pane is open; poll them here.
        .task {
            while !Task.isCancelled {
                await viewModel.refreshContinuityReceipts()
                do {
                    try await Task.sleep(for: .seconds(15))
                } catch {
                    return
                }
            }
        }
        .confirmationDialog("Revoke Sync?", isPresented: $showingRevokeSyncConfirmation, titleVisibility: .visible) {
            Button("Revoke Sync", role: .destructive) {
                Task { await viewModel.revokeAppConnection() }
            }
        } message: {
            Text("This turns off Continuity Sync on this Mac and removes the latest shared update for iPhone and iPad.")
        }
    }
}
#endif
