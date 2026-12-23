//
//  ProviderSettingsPane.swift
//  AgentUsage
//

#if os(macOS)
import AgentUsageKit
import SwiftUI

/// One toggle per shipped provider. A provider turned off is not fetched, is
/// hidden on this Mac, and is no longer shared with iPhone and iPad.
struct ProviderSettingsPane: View {
    @Environment(UsageViewModel.self) private var viewModel

    var body: some View {
        Form {
            Section {
                ForEach(ProviderSettings.shippedProviders) { provider in
                    Toggle(isOn: binding(for: provider)) {
                        Label(provider)
                    }
                    // At least one provider stays on.
                    .disabled(isLastEnabled(provider))
                    .help(helpText(for: provider))
                }
            } footer: {
                Text(
                    "\(Constants.appDisplayName) stops checking a provider you turn off, hides it on this Mac, "
                        + "and stops sharing it with iPhone and iPad. At least one provider stays on."
                )
            }

            if viewModel.isProviderEnabled(.claude) {
                ClaudeLoginRenewalSection()
            }
        }
        .formStyle(.grouped)
    }

    private func isLastEnabled(_ provider: Provider) -> Bool {
        viewModel.isProviderEnabled(provider) && !viewModel.canDisableProvider(provider)
    }

    private func helpText(for provider: Provider) -> String {
        isLastEnabled(provider)
            ? "At least one provider must stay on"
            : "Show \(provider.displayName) usage"
    }

    private func binding(for provider: Provider) -> Binding<Bool> {
        Binding(
            get: { viewModel.isProviderEnabled(provider) },
            set: { enabled in
                Task { await viewModel.setProviderEnabled(provider, enabled: enabled) }
            }
        )
    }
}
#endif
