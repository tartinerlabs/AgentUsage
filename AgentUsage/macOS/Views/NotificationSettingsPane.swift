//
//  NotificationSettingsPane.swift
//  AgentUsage
//

#if os(macOS)
import AppKit
import SwiftUI

struct NotificationSettingsPane: View {
    @Environment(UsageViewModel.self) private var viewModel
    @State private var notificationSettings = NotificationSettings.load()

    private var denied: Bool {
        viewModel.notificationPermissionState == .denied
    }

    var body: some View {
        Form {
            // The pane's most important state, first, with the way out.
            if denied {
                Section {
                    LabeledContent {
                        Button("Open Notification Settings…") {
                            openNotificationSettings()
                        }
                    } label: {
                        Label {
                            Text("Notifications are off")
                            Text("Turn on notifications for \(Constants.appDisplayName) in System Settings.")
                        } icon: {
                            Image(systemName: "bell.slash").foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Group {
                Section {
                    Toggle("Usage Alerts", isOn: notificationsEnabledBinding)
                } footer: {
                    Text("Notifies when a limit crosses 25%, 50%, 75% or 100%, and when a near-limit window resets.")
                }

                Section {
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
                } footer: {
                    Text(
                        "Reset alerts are scheduled for any window at 90% or more. The extra usage alert fires "
                            + "when on-demand spend starts, if your provider account allows it."
                    )
                }
                // Dependent toggles dim instead of disappearing, so the pane doesn't jump.
                .disabled(!viewModel.notificationsEnabled)

                Section {
                    LabeledContent("Test Notification") {
                        Button("Send Test") {
                            Task { await viewModel.sendTestNotification() }
                        }
                    }
                    if case .failed(let message) = viewModel.notificationTestResult {
                        Label("Could not send the test: \(message)", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Uses made-up numbers, so it works before any usage has loaded.")
                }
            }
            // Dimmed while the system blocks notifications.
            .disabled(denied)
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            await viewModel.refreshNotificationPermissionState()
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

    private func openNotificationSettings() {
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
}
#endif
