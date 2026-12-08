//
//  SettingsTabView.swift
//  AgentUsage
//

#if os(macOS)
import AgentUsageKit
import AppKit
import SwiftUI

/// The Settings scene's panes, in toolbar order. Debug exists in DEBUG builds only.
enum SettingsPane: String, Identifiable {
    case general, menuBar, providers, notifications, sync, dataAccess
    #if DEBUG
    case debug
    #endif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .menuBar: "Menu Bar"
        case .providers: "Providers"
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

/// The Settings scene: a `TabView` of grouped `Form` panes.
struct SettingsTabView: View {
    @Environment(UsageViewModel.self) private var viewModel
    // Direct-distribution updater support is dormant while releases use App Store/TestFlight.
    // @EnvironmentObject private var updaterController: UpdaterController

    @State var selection: SettingsPane = .general

    var body: some View {
        TabView(selection: $selection) {
            Tab(SettingsPane.general.title, systemImage: SettingsPane.general.systemImage, value: .general) {
                GeneralSettingsPane()
            }
            Tab(SettingsPane.menuBar.title, systemImage: SettingsPane.menuBar.systemImage, value: .menuBar) {
                MenuBarSettingsPane()
            }
            Tab(SettingsPane.providers.title, systemImage: SettingsPane.providers.systemImage, value: .providers) {
                ProviderSettingsPane()
            }
            Tab(
                SettingsPane.notifications.title,
                systemImage: SettingsPane.notifications.systemImage,
                value: .notifications
            ) {
                NotificationSettingsPane()
            }
            Tab(SettingsPane.sync.title, systemImage: SettingsPane.sync.systemImage, value: .sync) {
                SyncSettingsPane()
            }
            Tab(SettingsPane.dataAccess.title, systemImage: SettingsPane.dataAccess.systemImage, value: .dataAccess) {
                DataAccessSettingsPane()
            }
            #if DEBUG
            Tab(SettingsPane.debug.title, systemImage: SettingsPane.debug.systemImage, value: .debug) {
                DebugSettingsPane()
            }
            #endif
        }
        .scrollContentBackground(.hidden)
        // Settings windows on macOS are a fixed width; each pane sizes its height.
        .frame(width: 600)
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
}

#if DEBUG
/// Debug-only switches. Not compiled into Release builds.
private struct DebugSettingsPane: View {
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
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif

#Preview("Settings · General") {
    SettingsTabView()
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
}

#Preview("Settings · Menu Bar") {
    SettingsTabView(selection: .menuBar)
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
}

#Preview("Settings · Providers") {
    SettingsTabView(selection: .providers)
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
}

#Preview("Settings · Notifications") {
    SettingsTabView(selection: .notifications)
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
}

#Preview("Settings · Sync") {
    SettingsTabView(selection: .sync)
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
}

#Preview("Settings · Data Access") {
    SettingsTabView(selection: .dataAccess)
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
}
#endif
