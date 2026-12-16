//
//  SettingsView+iOS.swift
//  AgentUsage
//

#if os(iOS)
import AgentUsageKit
import SwiftUI
import UIKit

/// iOS Settings view
struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(UsageViewModel.self) private var viewModel
    @Environment(ProStore.self) private var proStore
    @Environment(\.presentProPaywall) private var presentProPaywall
    @Environment(\.scenePhase) private var scenePhase
    @State private var notificationSettings = NotificationSettings.load()
    @State private var showingRevokeSyncConfirmation = false
    @State private var showingRevokeSyncPopover = false
    @AppStorage(Analytics.enabledKey) private var analyticsEnabled = true
    @State private var restoreMessage: String?
    @State var purchaseDetailsExpanded = false

    var body: some View {
        @Bindable var viewModel = viewModel

        Form {
            proSection

            Section {
                Picker("Refresh Interval", selection: $viewModel.refreshInterval) {
                    ForEach(RefreshFrequency.allCases) { frequency in
                        Text(frequency.displayName).tag(frequency)
                    }
                }
            } header: {
                Text("Auto Refresh")
            } footer: {
                if viewModel.refreshInterval == .adaptive {
                    Text("Your Mac fetches usage at an adaptive pace, faster while a limit is filling. This device checks for what it shares every 5 minutes.")
                }
            }

            Section {
                Toggle(isOn: notificationsEnabledBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Usage Alerts")
                        Text("Notify when usage crosses 25%, 50%, 75%, or 100%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if viewModel.notificationPermissionState == .denied {
                    Label("Notifications are disabled in iOS Settings", systemImage: "bell.slash")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Button("Open Settings") {
                        openSystemSettings()
                    }
                } else {
                    if viewModel.notificationsEnabled {
                        Toggle("Reset Alerts", isOn: Binding(
                            get: { notificationSettings.notifyOnReset },
                            set: { enabled in
                                notificationSettings.notifyOnReset = enabled
                                Task { await viewModel.setNotifyOnReset(enabled) }
                            }
                        ))

                        Toggle("Extra Usage Alert", isOn: Binding(
                            get: { notificationSettings.notifyExtraUsage },
                            set: {
                                notificationSettings.notifyExtraUsage = $0
                                notificationSettings.save()
                            }
                        ))
                    }

                    Button("Send Test Notification") {
                        Task { await viewModel.sendTestNotification() }
                    }

                    notificationTestStatus
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("Alerts arrive when your Mac shares new usage.")
            }

            // Manual pinning is the pin on the Usage tab; only the standing
            // preference lives here.
            Section {
                Toggle("Pin at Limit", isOn: autoPinBinding)
                    .disabled(!proStore.isUnlocked)
            } header: {
                Text("Live Activity")
            } footer: {
                if proStore.isUnlocked {
                    Text("Pins a 5-hour window to the Lock Screen when it reaches its limit.")
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Part of Agent Usage Pro.")
                        Button("Unlock Agent Usage Pro…") {
                            presentProPaywall(.pinAtLimit)
                        }
                        .tint(ProPalette.accent(colorScheme))
                        .font(.footnote)
                    }
                }
            }

            Section {
                Toggle("Show Extra Usage", isOn: $viewModel.showExtraUsageIndicators)
            } header: {
                Text("Display")
            } footer: {
                Text("Show on-demand spend when a provider reports it.")
            }

            Section("Continuity Sync") {
                AppConnectionStatusView(
                    status: viewModel.appConnectionStatus,
                    networkStatus: viewModel.continuityNetworkStatus
                )

                if viewModel.appConnectionRevoked {
                    Button {
                        Task { await viewModel.resumeAppConnection() }
                    } label: {
                        Label("Resume Sync", systemImage: "link")
                    }
                } else {
                    revokeSyncButton
                }
            }

            if !viewModel.removableDeviceLedgers.isEmpty {
                Section {
                    ForEach(viewModel.removableDeviceLedgers) { ledger in
                        SyncedMacRow(ledger: ledger)
                    }
                    if let message = viewModel.deviceRemovalErrorMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Macs")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Macs sharing token and cost usage. Remove one that no longer runs \(Constants.appDisplayName).")
                        if viewModel.anyMacNeedsUpdate {
                            Text("To update a Mac, open the App Store on it and choose Updates. Its features fill in after it next shares.")
                        }
                    }
                }
            }

            Section("Setup") {
                Button {
                    NotificationCenter.default.post(name: .showOnboarding, object: nil)
                } label: {
                    Label("Run Setup Again", systemImage: "sparkles")
                }
            }

            Section {
                Toggle("Share Anonymous Analytics", isOn: $analyticsEnabled)
                    .onChange(of: analyticsEnabled) { _, enabled in Analytics.setEnabled(enabled) }
            } header: {
                Text("Privacy")
            } footer: {
                Text("Sends anonymous events, such as which settings you change, to help improve \(Constants.appDisplayName). Never includes credentials, file paths, account names or spend.")
            }

            Section {
                LabeledContent("Version", value: Bundle.main.marketingVersion)
                LabeledContent("Build", value: Bundle.main.buildNumber)
                    .monospacedDigit()
                Link(destination: Constants.privacyPolicyURL) {
                    Label("Privacy Policy", systemImage: "hand.raised")
                }
                Link(destination: URL(string: "https://github.com/tartinerlabs/AgentUsage")!) {
                    Label("GitHub", systemImage: "link")
                }
                Link(destination: URL(string: "https://github.com/tartinerlabs/AgentUsage/issues")!) {
                    Label("Report Issue", systemImage: "ladybug")
                }
            } header: {
                Text("About")
            } footer: {
                Text(aboutFooter)
            }

        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.refreshNotificationPermissionState()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await viewModel.refreshNotificationPermissionState() }
        }
        .confirmationDialog("Revoke Sync?", isPresented: $showingRevokeSyncConfirmation, titleVisibility: .visible) {
            Button("Revoke Sync", role: .destructive) {
                Task { await viewModel.revokeAppConnection() }
            }
        } message: {
            Text("This turns off Continuity Sync for this device and clears shared app data from this device.")
        }
    }

    private var notificationsEnabledBinding: Binding<Bool> {
        Binding(
            get: { viewModel.notificationsEnabled },
            set: { enabled in
                Task { await viewModel.setNotificationsEnabled(enabled) }
            }
        )
    }

    private var proSection: some View {
        Section {
            Group {
                if proStore.isUnlocked {
                    proCard
                        .accessibilityElement(children: .combine)
                } else {
                    Button {
                        presentProPaywall(.settings)
                    } label: {
                        proCard
                    }
                    .buttonStyle(.plain)
                }
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            .listRowBackground(
                LinearGradient(colors: [ProPalette.decoration.opacity(0.22), ProPalette.highlight(colorScheme).opacity(0.6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
            )

            if proStore.isUnlocked {
                // Keep the details as sibling rows so Form uses the same inset throughout.
                Button {
                    withAnimation { purchaseDetailsExpanded.toggle() }
                } label: {
                    HStack {
                        Text("Purchase Details")
                        Spacer()
                        Image(systemName: purchaseDetailsExpanded ? "chevron.down" : "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(purchaseDetailsExpanded ? "Expanded" : "Collapsed")

                if purchaseDetailsExpanded {
                    Text("Your one-time purchase covers iPhone and iPad on the same Apple Account.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    restoreButton
                    Link("Request a Refund", destination: URL(string: "https://reportaproblem.apple.com")!)
                }
            } else {
                restoreButton
            }
        } footer: {
            if !proStore.isUnlocked {
                Text("One purchase covers your iPhone and iPad.")
            }
        }
        .tint(ProPalette.accent(colorScheme))
        .alert("Restore Purchases", isPresented: restoreMessageBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreMessage ?? "")
        }
    }

    private var proCard: some View {
        HStack(spacing: 14) {
            Image("AgentUsageMark")
                .resizable()
                .scaledToFit()
                .frame(width: 50, height: 50)
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Agent Usage Pro")
                    .font(.headline)
                Text("Widgets, Live Activities and usage across Macs")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: proStore.isUnlocked ? "checkmark.seal.fill" : "arrow.right.circle.fill")
                        .accessibilityHidden(true)
                    Text(proStore.isUnlocked ? "Active · Lifetime access" : "Explore Pro")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private var restoreButton: some View {
        Button {
            Task { restoreMessage = await proStore.restore() }
        } label: {
            if proStore.isRestoring {
                ProgressView()
            } else {
                Text("Restore Purchases")
            }
        }
        .disabled(proStore.isRestoring)
    }

    private var restoreMessageBinding: Binding<Bool> {
        Binding(
            get: { restoreMessage != nil },
            set: { isPresented in
                if !isPresented { restoreMessage = nil }
            }
        )
    }

    private var autoPinBinding: Binding<Bool> {
        Binding(
            // Off while locked; the stored preference returns after a purchase.
            get: { proStore.isUnlocked && viewModel.autoPinLiveActivityAtLimit },
            set: { enabled in
                Task { await viewModel.setAutoPinLiveActivityAtLimit(enabled) }
            }
        )
    }

    /// The same not-affiliated disclaimer as the Mac's About panel, then the
    /// copyright from the generated Info.plist.
    private var aboutFooter: String {
        let disclaimer = Constants.notAffiliatedDisclaimer
        guard let copyright = Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String,
              !copyright.isEmpty else { return disclaimer }
        return "\(disclaimer)\n\n\(copyright)"
    }

    private func openSystemSettings() {
        guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(settingsURL)
    }

    @ViewBuilder
    private var notificationTestStatus: some View {
        switch viewModel.notificationTestResult {
        case .some(.sent):
            EmptyView()
        case .some(.permissionDenied):
            Label("Notifications are disabled in iOS Settings.", systemImage: "bell.slash")
                .foregroundStyle(.secondary)
        case .some(.failed(let message)):
            Label("Could not send the test: \(message)", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private var revokeSyncButton: some View {
        if #available(iOS 26.0, *) {
            Button(role: .destructive) {
                showingRevokeSyncPopover = true
            } label: {
                Label("Revoke Sync", systemImage: "link.badge.minus")
            }
            .disabled(viewModel.isRevokingAppConnection)
            .popover(
                isPresented: $showingRevokeSyncPopover,
                attachmentAnchor: .rect(.bounds),
                arrowEdge: .bottom
            ) {
                RevokeSyncConfirmationPopover(
                    isRevoking: viewModel.isRevokingAppConnection,
                    onCancel: { showingRevokeSyncPopover = false },
                    onRevoke: {
                        showingRevokeSyncPopover = false
                        Task { await viewModel.revokeAppConnection() }
                    }
                )
                .presentationCompactAdaptation(.popover)
            }
        } else {
            Button(role: .destructive) {
                showingRevokeSyncConfirmation = true
            } label: {
                Label("Revoke Sync", systemImage: "link.badge.minus")
            }
            .disabled(viewModel.isRevokingAppConnection)
        }
    }
}

private struct RevokeSyncConfirmationPopover: View {
    let isRevoking: Bool
    let onCancel: () -> Void
    let onRevoke: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Revoke Sync?")
                    .font(.headline)
                Text("This turns off Continuity Sync for this device and clears shared app data from this device.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Button("Cancel") {
                    onCancel()
                }
                .buttonStyle(.bordered)
                .disabled(isRevoking)

                Button(role: .destructive) {
                    onRevoke()
                } label: {
                    if isRevoking {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Revoke Sync")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(isRevoking)
            }
        }
        .padding(18)
        .frame(width: 320, alignment: .leading)
    }
}

#Preview {
    NavigationStack {
        SettingsView()
            .environment(UsageViewModel())
            .environment(ProStore())
    }
}

#Preview("Pro active", traits: .fixedLayout(width: 780, height: 760)) {
    let storage = WidgetDataStorage(suiteName: "AgentUsage.Preview.ActivePro")
    let _ = storage.setProUnlocked(true)
    HStack(spacing: 0) {
        ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
            NavigationStack { SettingsView(purchaseDetailsExpanded: true) }
                .environment(UsageViewModel())
                .environment(ProStore(storage: storage))
                .environment(\.colorScheme, scheme)
        }
    }
}
#endif
