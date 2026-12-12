//
//  SettingsPane.swift
//  AgentUsage
//

#if os(macOS)
import AgentUsageKit
import SwiftUI

/// The Settings panes, in sidebar order. They live in the main window's
/// sidebar under "Settings". Debug exists in DEBUG builds only.
enum SettingsPane: String, CaseIterable, Identifiable {
    case general, menuBar, providers, notifications, sync, dataAccess
    #if DEBUG
    case debug
    #endif

    var id: String { rawValue }

    /// The panes the sidebar lists. Screenshots leave Debug out.
    static var sidebarCases: [SettingsPane] {
        #if DEBUG
        ScreenshotMode.isActive ? allCases.filter { $0 != .debug } : allCases
        #else
        allCases
        #endif
    }

    var title: String {
        switch self {
        case .general: "General"
        case .menuBar: "Menu Bar"
        // Not "Providers": the sidebar already has a Providers section of usage screens.
        case .providers: "Tracking"
        case .notifications: "Notifications"
        case .sync: "Sync"
        case .dataAccess: "Data Access"
        #if DEBUG
        case .debug: "Debug"
        #endif
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .menuBar: "menubar.rectangle"
        case .providers: "switch.2"
        case .notifications: "bell.badge"
        case .sync: "laptopcomputer.and.iphone"
        case .dataAccess: "lock.shield"
        #if DEBUG
        case .debug: "ladybug"
        #endif
        }
    }
}

extension SettingsPane {
    /// The pane's grouped form, shown in the main window's detail column.
    @ViewBuilder
    var content: some View {
        switch self {
        case .general: GeneralSettingsPane()
        case .menuBar: MenuBarSettingsPane()
        case .providers: ProviderSettingsPane()
        case .notifications: NotificationSettingsPane()
        case .sync: SyncSettingsPane()
        case .dataAccess: DataAccessSettingsPane()
        #if DEBUG
        case .debug: DebugSettingsPane()
        #endif
        }
    }
}

// App Store and TestFlight own update discovery and installation. Restore this
// section (in the General pane) only if a separate direct-distribution build
// brings Sparkle back.
/*
    if !Bundle.main.isAppStoreBuild {
        Section("Updates") {
            Toggle("Automatic Updates", isOn: Binding(
                get: { updaterController.automaticallyChecksForUpdates },
                set: { updaterController.automaticallyChecksForUpdates = $0 }
            ))

            LabeledContent("Check for Updates") {
                HStack(spacing: 8) {
                    if let result = updaterController.lastCheckResult {
                        Label(result.message, systemImage: result.systemImage)
                            .font(.caption)
                            .foregroundStyle(resultColor(for: result))
                            .lineLimit(1)
                    }

                    if updaterController.isChecking {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Check Now") {
                            updaterController.checkForUpdates()
                        }
                        .disabled(!updaterController.canCheckForUpdates)
                    }
                }
            }

            LabeledContent("Last Checked", value: updaterController.lastCheckDescription)
        }
    }

    private func resultColor(for result: UpdateCheckResult) -> Color {
        switch result {
        case .upToDate:
            return .green
        case .updateAvailable:
            return .blue
        case .error:
            return .orange
        }
    }
*/

#if DEBUG
/// Debug-only switches. Not compiled into Release builds.
struct DebugSettingsPane: View {
    @Environment(UsageViewModel.self) private var viewModel

    var body: some View {
        @Bindable var viewModel = viewModel

        Form {
            Section {
                Toggle("Simulate 100% Usage", isOn: $viewModel.debugSimulate100Percent)
                LabeledContent("Reset Notification") {
                    Button("Send") {
                        Task { await NotificationService.shared.sendTestResetNotification() }
                    }
                }
                .disabled(!viewModel.debugSimulate100Percent)

                // Restore with the updater integration for a future direct-distribution build.
                /*
                LabeledContent("Force Background Check") {
                    Button("Check") {
                        updaterController.checkForUpdatesInBackground()
                    }
                }
                */
            } footer: {
                Text("Shows the countdown in the menu bar as if a limit were reached. Only in Debug builds.")
            }
        }
        .formStyle(.grouped)
    }
}
#endif

#Preview("Settings · General") {
    NavigationStack { SettingsPane.general.content }
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
}

#Preview("Settings · Menu Bar") {
    NavigationStack { SettingsPane.menuBar.content }
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
}
#endif
