//
//  ContinuityOnboardingView.swift
//  AgentUsage
//

#if os(iOS)
import SwiftUI

struct ContinuityOnboardingView: View {
    let onComplete: () -> Void
    let onSkip: () -> Void

    @Environment(UsageViewModel.self) private var viewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var connectionState: ContinuityOnboardingMap.ConnectionState = .idle
    @State private var statusMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                Spacer(minLength: 16)
                brandHeader
                introduction
                connectionMap
                actions
                privacyNote
                Spacer(minLength: 16)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .interactiveDismissDisabled()
        .task {
            await viewModel.initializeIfNeeded()
            updateFromCurrentConnectionState()
        }
    }

    private var brandHeader: some View {
        HStack(spacing: 12) {
            Image("AgentUsageMark")
                .resizable()
                .scaledToFit()
                .frame(width: 60, height: 60)

            Text(Constants.appDisplayName)
                .font(.title.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }

    private var introduction: some View {
        VStack(spacing: 12) {
            Text(connectionState == .connected ? "You’re connected" : "Your usage, wherever you are")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("onboarding.title")

            Text(introductionText)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 560)

            Group {
                if connectionState == .connected {
                    Label("Ready · Updated from your Mac", systemImage: "checkmark.circle.fill")
                } else {
                    Text("Companion setup")
                }
            }
                .font(.caption.weight(.semibold))
                .foregroundStyle(connectionState == .connected ? .green : .secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
        }
        .animation(reduceMotion ? nil : .snappy, value: connectionState)
    }

    private var connectionMap: some View {
        VStack(spacing: 14) {
            ContinuityOnboardingMap(
                state: connectionState,
                highlightsMobileDevice: true
            )

            if let statusMessage {
                Label(
                    statusMessage,
                    systemImage: connectionState == .waiting
                        ? "clock.fill"
                        : "checkmark.circle.fill"
                )
                .font(.caption)
                .foregroundStyle(connectionState == .waiting ? .orange : .green)
                .multilineTextAlignment(.center)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.12), lineWidth: 1)
        }
        .animation(reduceMotion ? nil : .smooth, value: statusMessage)
    }

    @ViewBuilder
    private var actions: some View {
        if connectionState == .connected {
            Button("Continue") {
                onComplete()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Constants.brandPrimary)
            .foregroundStyle(.background)
            .transition(.scale(scale: 0.96).combined(with: .opacity))
        } else {
            Button {
                Task { await checkConnection() }
            } label: {
                HStack(spacing: 8) {
                    if connectionState == .connecting {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(connectionState == .waiting ? "Check Again" : "Check for Updates")
                }
                .frame(maxWidth: 260)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Constants.brandPrimary)
            // A disabled prominent button turns grey, where the inverted label vanishes.
            .foregroundStyle(connectionState == .connecting ? AnyShapeStyle(.secondary) : AnyShapeStyle(.background))
            .disabled(connectionState == .connecting)

            Button("Explore Without Data") {
                onSkip()
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private var privacyNote: some View {
        Label("Usage snapshots sync through your private iCloud database", systemImage: "lock.fill")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    private var introductionText: String {
        if connectionState == .connected {
            return "Your Mac shared the latest usage snapshot. Agent Usage will keep this device updated automatically."
        }
        return "Agent Usage for iPhone and iPad receives usage snapshots from Agent Usage on your Mac through iCloud."
    }

    private func checkConnection() async {
        statusMessage = nil
        connectionState = .connecting
        await viewModel.refreshContinuitySync()
        updateFromCurrentConnectionState()
    }

    private func updateFromCurrentConnectionState() {
        switch viewModel.appConnectionStatus {
        case .linked, .syncedFromMac:
            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.72)) {
                connectionState = .connected
                statusMessage = "Latest usage received from your Mac."
            }
        case .revoked:
            connectionState = .waiting
            statusMessage = "Continuity Sync is off. Resume it in Settings, then check again."
        case .checking:
            // The map already says it's waiting for the Mac.
            connectionState = .waiting
            statusMessage = nil
        default:
            connectionState = .waiting
            statusMessage = viewModel.appConnectionStatus.detail
        }
    }
}

#if DEBUG
#Preview("Continuity onboarding") {
    ContinuityOnboardingView(onComplete: {}, onSkip: {})
        .environment(UsageViewModel(defaults: UserDefaults(suiteName: "ContinuityOnboardingPreview")!))
}
#endif
#endif
