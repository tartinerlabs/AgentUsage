//
//  ContinuityOnboardingView.swift
//  AgentUsage
//

#if os(iOS)
import AgentUsageKit
import SwiftUI

/// First run on iPhone and iPad. Usage only ever comes from the Mac, so the
/// screen says what to do there, then moves on by itself once the first
/// snapshot arrives.
struct ContinuityOnboardingView: View {
    let onComplete: () -> Void
    let onSkip: () -> Void

    @Environment(UsageViewModel.self) private var viewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isConnected: Bool {
        switch viewModel.appConnectionStatus {
        case .linked, .syncedFromMac: true
        default: false
        }
    }

    var body: some View {
        Group {
            if isConnected {
                connectedList
            } else {
                setupList
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 24, for: .scrollContent)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom) {
            actions
                .frame(maxWidth: 520)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
        }
        .interactiveDismissDisabled()
        .animation(reduceMotion ? nil : .smooth, value: isConnected)
        .task {
            await viewModel.initializeIfNeeded()
        }
    }

    // MARK: Waiting for the Mac

    private var setupList: some View {
        List {
            Section {
                header(
                    title: "Finish setup on your Mac",
                    message: "Your Mac reads your \(ProviderSettings.shippedProviderNames) limits and sends them here."
                ) {
                    Image("AgentUsageMark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .accessibilityHidden(true)
                }
            }

            Section {
                step(1, "Install \(Constants.appDisplayName) on your Mac", detail: "Search for it on the Mac App Store")
                step(2, "Choose your home folder", detail: "So it can read your CLI usage logs")
                step(3, "Use the same iCloud account", detail: "Usage then arrives here on its own")
                step(4, "Keep it up to date", detail: "New features here need the latest version on your Mac")
            } footer: {
                Label("Logs stay on your Mac. Only usage totals sync, through your private iCloud.", systemImage: "lock.fill")
            }
        }
        // A pull is the manual check; a push from the Mac also moves this on.
        .refreshable {
            await viewModel.refreshContinuitySync()
        }
    }

    private func step(_ number: Int, _ title: String, detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "\(number).circle.fill")
                .font(.title2)
                .foregroundStyle(.tint)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var status: some View {
        if case .revoked = viewModel.appConnectionStatus {
            Label("Continuity Sync is off on this device. Turn it on in Settings.", systemImage: "pause.circle")
                .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 8) {
                ProgressView()
                Text("Waiting for your Mac…")
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Connected

    private var connectedList: some View {
        List {
            Section {
                header(
                    title: "You’re all set",
                    message: "Usage from your Mac arrived. It keeps this \(UIDevice.current.localizedModel) up to date from here on."
                ) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                }
            }

            Section("Now Showing") {
                ForEach(Provider.allCases.filter(viewModel.availableProviders.contains)) { provider in
                    Label(provider)
                }
            }
        }
    }

    // MARK: Shared pieces

    private func header(title: String, message: String, @ViewBuilder image: () -> some View) -> some View {
        VStack(spacing: 10) {
            image()
            Text(title)
                .font(.title.bold())
                .foregroundStyle(.primary)
                .padding(.top, 6)
                .accessibilityIdentifier("onboarding.title")
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
    }

    @ViewBuilder
    private var actions: some View {
        if isConnected {
            Button {
                onComplete()
            } label: {
                Text("Continue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        } else {
            VStack(spacing: 6) {
                status
                    .padding(.bottom, 10)

                Button("Explore Without Data") {
                    onSkip()
                }
                .buttonStyle(.borderless)
                .controlSize(.large)

                Text("You can finish setup later in Settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#if DEBUG
#Preview("Waiting for Mac") {
    ContinuityOnboardingView(onComplete: {}, onSkip: {})
        .environment(UsageViewModel(defaults: UserDefaults(suiteName: "ContinuityOnboardingPreview")!))
}
#endif
#endif
