//
//  SyncedMacRow.swift
//  AgentUsage
//

import SwiftUI
import AgentUsageKit

/// One Mac sharing local usage through Continuity Sync, with a confirmed
/// Remove action for a Mac that no longer runs AgentUsage.
struct SyncedMacRow: View {
    let ledger: DeviceUsageLedger

    @Environment(UsageViewModel.self) private var viewModel
    @State private var showingRemoveConfirmation = false

    /// Nil while this Mac's build shares everything iPhone and iPad show.
    private var updateNote: String? {
        viewModel.featuresNeedingUpdate(on: ledger).isEmpty ? nil : "Update for newer features"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "desktopcomputer")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(ledger.deviceName)
                Text("Updated \(ledger.publishedAt, format: .relative(presentation: .named))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let note = updateNote {
                    // Orange marks the status; the words stay secondary so they read at caption size.
                    // An HStack rather than a Label, which a List row would
                    // push into its icon column.
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text(note)
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .padding(.top, 1)
                }
            }

            Spacer(minLength: 12)

            if viewModel.removingDeviceIDs.contains(ledger.deviceID) {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button("Remove", role: .destructive) {
                    showingRemoveConfirmation = true
                }
                .accessibilityLabel("Remove \(ledger.deviceName)")
            }
        }
        .accessibilityElement(children: .contain)
        .confirmationDialog(
            "Remove \(ledger.deviceName)?",
            isPresented: $showingRemoveConfirmation,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                Task { await viewModel.removeDevice(ledger) }
            }
        } message: {
            Text("Its token and cost usage leaves the All Macs totals. If \(Constants.appDisplayName) runs on that Mac again, it shares its usage again.")
        }
    }
}

#if DEBUG && os(iOS)
/// Two Macs sharing usage, the second on an older build.
@MainActor
private func macsPreviewLedgers() -> (UsageViewModel, [DeviceUsageLedger]) {
    let now = Date()
    let ledgers = [
        DeviceUsageLedger(
            deviceID: "studio",
            deviceName: "Studio",
            anchorDay: DeviceUsageLedger.dayKey(for: now),
            publishedAt: now.addingTimeInterval(-180),
            providers: []
        ),
        DeviceUsageLedger(
            deviceID: "air",
            deviceName: "MacBook Air",
            anchorDay: DeviceUsageLedger.dayKey(for: now),
            publishedAt: now.addingTimeInterval(-720),
            providers: [],
            featureLevel: 0
        ),
    ]
    let viewModel = UsageViewModel(defaults: UserDefaults(suiteName: "SyncedMacRowPreview")!)
    viewModel.seedDeviceLedgersForPreview(ledgers)
    return (viewModel, ledgers)
}

#Preview("Macs · one needs an update") {
    let (viewModel, ledgers) = macsPreviewLedgers()
    List {
        Section("Macs") {
            ForEach(ledgers) { ledger in
                SyncedMacRow(ledger: ledger)
            }
        }
    }
    .environment(viewModel)
}
#endif
