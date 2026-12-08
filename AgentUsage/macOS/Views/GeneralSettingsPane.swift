//
//  GeneralSettingsPane.swift
//  AgentUsage
//

#if os(macOS)
import AgentUsageKit
import SwiftUI

/// Launch at Login, ⌘Q, refresh cadence, extra-usage display, the setup guide,
/// and the selectable version string.
struct GeneralSettingsPane: View {
    @Environment(UsageViewModel.self) private var viewModel
    @StateObject private var launchAtLogin = LaunchAtLoginService.shared
    @AppStorage(Constants.commandQClosesWindowKey) private var commandQClosesWindow = false

    var body: some View {
        @Bindable var viewModel = viewModel

        Form {
            Section {
                Toggle("Launch at Login", isOn: $launchAtLogin.isEnabled)
                Toggle("⌘Q Closes Window", isOn: $commandQClosesWindow)
            } footer: {
                Text("When on, ⌘Q hides the window and Settings instead of quitting. Quit from the menu bar popover.")
            }

            Section {
                Picker("Refresh Usage", selection: $viewModel.refreshInterval) {
                    ForEach(RefreshFrequency.allCases) { frequency in
                        Text(frequency.displayName).tag(frequency)
                    }
                }
                Toggle("Show Extra Usage", isOn: $viewModel.showExtraUsageIndicators)
            } footer: {
                Text("Extra usage adds the on-demand spend line, its meter and its cost to a provider when the provider reports it.")
            }

            Section {
                LabeledContent("Setup Guide") {
                    Button("Run Setup Again…") {
                        NotificationCenter.default.post(name: .showOnboarding, object: nil)
                    }
                }
            } footer: {
                Text("Walks through local data access and Continuity Sync again.")
            }

            Section {
                // Selectable so it can be pasted into a bug report.
                LabeledContent("Version") {
                    Text(Bundle.main.appVersion)
                        .monospacedDigit()
                        .textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
