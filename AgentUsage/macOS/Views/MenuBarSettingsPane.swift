//
//  MenuBarSettingsPane.swift
//  AgentUsage
//

#if os(macOS)
import AgentUsageKit
import SwiftUI

/// How many providers the status item shows, and which quota windows each one
/// pins, one section per provider.
struct MenuBarSettingsPane: View {
    @Environment(UsageViewModel.self) private var viewModel

    var body: some View {
        @Bindable var viewModel = viewModel

        Form {
            Section {
                Picker("Providers Shown", selection: $viewModel.menuBarMaximumProviders) {
                    ForEach(Array(MenuBarSettingsManager.maximumProvidersRange), id: \.self) { count in
                        Text("Up to \(count)").tag(count)
                    }
                }
            } footer: {
                Text("The most recently used providers appear first. A provider with no live pinned limit takes no space.")
            }

            ForEach(viewModel.menuBarProviders) { provider in
                Section {
                    ForEach(viewModel.menuBarWindowOptions(for: provider)) { window in
                        Toggle(window.displayName, isOn: pinBinding(window.id, provider: provider))
                            .toggleStyle(.checkbox)
                            .disabled(
                                !viewModel.isMenuBarWindowPinned(window.id, for: provider)
                                    && !viewModel.canPinMenuBarWindow(window.id, for: provider)
                            )
                    }
                } header: {
                    HStack {
                        Label(provider)
                        Spacer()
                        Text(
                            "\(viewModel.menuBarPinnedWindows(for: provider).count) of "
                                + "\(MenuBarSettingsManager.maximumPinsPerProvider) pinned"
                        )
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        // The pin list grows with providers and windows, so this pane scrolls.
        .frame(height: 560)
    }

    private func pinBinding(_ window: UsageWindowID, provider: Provider) -> Binding<Bool> {
        Binding(
            get: { viewModel.isMenuBarWindowPinned(window, for: provider) },
            set: { viewModel.setMenuBarWindowPinned(window, for: provider, isPinned: $0) }
        )
    }
}
#endif
