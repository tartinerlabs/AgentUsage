//
//  NotificationSettingsView.swift
//  AgentUsage
//
//  Which limits alert, and from what level: a Settings pane on the Mac, a page
//  under Settings on iPhone and iPad.
//

import AgentUsageKit
import SwiftUI

struct NotificationSettingsView: View {
    @Environment(UsageViewModel.self) private var viewModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            if viewModel.notificationPermissionState == .denied {
                Section {
                    LabeledContent("Notifications are off") {
                        Button("Open Settings", action: openSystemSettings)
                    }
                } footer: {
                    Text("Allow notifications for \(Constants.appDisplayName) in \(Self.systemSettingsName).")
                }
            } else {
                Section {
                    Toggle("Notifications", isOn: Binding(
                        get: { viewModel.notificationsEnabled },
                        set: { enabled in Task { await viewModel.setNotificationsEnabled(enabled) } }
                    ))
                }
            }

            Group {
                ForEach(providers) { provider in
                    AlertLevelSection(provider: provider, windows: windows(of: provider))
                }

                Section {
                    Toggle("When a nearly full limit resets", isOn: Binding(
                        get: { viewModel.notificationSettings.notifyOnReset },
                        set: { enabled in Task { await viewModel.setNotifyOnReset(enabled) } }
                    ))
                    Toggle("When extra usage starts", isOn: Binding(
                        get: { viewModel.notificationSettings.notifyExtraUsage },
                        set: { viewModel.setNotifyExtraUsage($0) }
                    ))
                }
            }
            // Dimmed rather than hidden, so the page doesn't jump.
            .disabled(!viewModel.notificationsEnabled)
        }
        .formStyle(.grouped)
        .readableFormWidth()
        .task(id: scenePhase) {
            await viewModel.refreshNotificationPermissionState()
        }
    }

    /// Providers that have reported a limit, in a fixed order.
    private var providers: [Provider] {
        Provider.allCases.filter { viewModel.availableProviders.contains($0) && !windows(of: $0).isEmpty }
    }

    private func windows(of provider: Provider) -> [UsageWindow] {
        viewModel.usageSnapshot(for: provider)?.windows ?? []
    }

    #if os(macOS)
    private static let systemSettingsName = "System Settings"

    private func openSystemSettings() {
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        let candidates = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleID)",
            "x-apple.systempreferences:com.apple.preference.notifications",
        ]
        for candidate in candidates {
            guard let url = URL(string: candidate) else { continue }
            if NSWorkspace.shared.open(url) { return }
        }
    }
    #else
    private static let systemSettingsName = "Settings"

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
    #endif
}

/// One provider's limits, each with where its alerts start.
private struct AlertLevelSection: View {
    let provider: Provider
    let windows: [UsageWindow]

    @Environment(UsageViewModel.self) private var viewModel

    var body: some View {
        Section(provider.displayName) {
            ForEach(windows) { window in
                Picker(window.shortLimitName, selection: Binding(
                    get: { viewModel.notificationSettings[provider, window.windowID] },
                    set: { level in
                        Task { await viewModel.setAlertLevel(level, for: window.windowID, of: provider) }
                    }
                )) {
                    ForEach(AlertLevel.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
            }
        }
    }
}

#if DEBUG
#Preview("Notifications") {
    NavigationStack {
        NotificationSettingsView()
            .navigationTitle("Notifications")
    }
    .environment(ScreenshotMode.makeViewModel())
    #if os(macOS)
    .frame(width: 560, height: 520)
    #endif
}
#endif
