//
//  MenuBarView.swift
//  AgentUsage
//

#if os(macOS)
import SwiftUI
import AgentUsageKit
internal import Combine

struct MenuBarView: View {
    @Environment(UsageViewModel.self) private var viewModel
    // Direct-distribution updater support is dormant while releases use App Store/TestFlight.
    // @EnvironmentObject private var updaterController: UpdaterController
    @Environment(\.openWindow) private var openWindow
    @AppStorage("selectedMainWindowTab") private var selectedTab: NavigationTarget = .section(.dashboard)
    @AppStorage(Constants.commandQClosesWindowKey) private var commandQClosesWindow = false

    @State private var lastRefreshTap: Date?
    @State private var now = Date()
    private let uiThrottle: TimeInterval = 5

    var body: some View {
        VStack(spacing: 0) {
            // Restore with the updater integration for a future direct-distribution build.
            /*
            if updaterController.updateAvailable {
                updateBanner.padding([.horizontal, .top], 16)
            }
            */

            if !viewModel.availableProviderSnapshots.isEmpty {
                VStack(spacing: 0) {
                    UsageOutlook(snapshots: viewModel.availableProviderSnapshots, now: now)
                        .padding(16)
                    Divider()
                }
            }

            // Every limit shows without scrolling unless the screen is too short for them.
            ViewThatFits(in: .vertical) {
                providerList.padding(16).fixedSize(horizontal: false, vertical: true)
                ScrollView { providerList.padding(16) }
                    .frame(height: Self.maximumListHeight)
                    .scrollIndicatorsFlash(onAppear: true)
            }
            .frame(maxHeight: Self.maximumListHeight)

            Divider()
            footer
        }
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        // The menu bar's own material takes on whatever is behind it, which can leave text
        // unreadable.
        .background(.windowBackground)
        .environment(\.secondaryText, Self.secondaryText)
        .background { closeWindowShortcut }
        .task {
            await viewModel.refreshIfStale()
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { date in
            now = date
        }
    }

    /// At least 4.5:1 on the window background, where the system's secondary grey is 3.1:1 in
    /// Light Mode.
    private static let secondaryText = Color.primary.opacity(0.75)

    /// The shortest screen's height without the menu bar, less room for the headline and footer.
    private static var maximumListHeight: CGFloat {
        (NSScreen.screens.map(\.visibleFrame.height).min() ?? 800) - 180
    }

    // MARK: - Data

    /// Providers in a fixed order, so rows don't move under the pointer on refresh.
    private var availableProviders: [Provider] {
        Provider.allCases.filter(viewModel.availableProviders.contains)
    }

    // MARK: - Provider list

    @ViewBuilder
    private var providerList: some View {
        let providers = availableProviders
        if providers.isEmpty {
            if viewModel.status(for: .claude) == .renewingLogin {
                ProgressView { Text("Renewing Claude Code’s login…").foregroundStyle(Self.secondaryText) }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else if let error = viewModel.errorMessage {
                errorSection(error: error)
            } else if viewModel.isNoUsageData {
                noUsageSection
            } else if !viewModel.isProviderEnabled(.claude) {
                // Only Claude reports a first-fetch error, so with it off the
                // list would show Loading forever.
                noProvidersSection
            } else {
                loadingSection
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(providers, id: \.self) { provider in
                    if provider != providers.first { Divider() }
                    providerGroup(provider)
                }
            }
        }
    }

    /// The provider's name and plan, which open its page, then any banked resets, every limit,
    /// any on-demand spend, and its cost.
    private func providerGroup(_ provider: Provider) -> some View {
        let snapshot = viewModel.usageSnapshot(for: provider)
        let status = viewModel.status(for: provider, now: now)
        return VStack(alignment: .leading, spacing: 10) {
            Button { showDetails(for: provider) } label: {
                HStack {
                    ProviderPaceHeader(provider: provider, planName: snapshot?.planName)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.caption.bold())
                        .foregroundStyle(Self.secondaryText)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show \(provider.displayName) details")

            if status != .fresh {
                ProviderFreshnessCaption(status: status, fetchedAt: snapshot?.fetchedAt, now: now)
            }
            if let resets = viewModel.bankedResets(for: provider, now: now) {
                LimitResetsRow(resets: resets, provider: provider, now: now)
            }
            if let snapshot, !snapshot.windows.isEmpty {
                ForEach(snapshot.windows) { window in
                    UsageRowView(
                        title: window.shortLimitName, usage: window, provider: provider, now: now,
                        showExtraUsage: viewModel.showExtraUsageIndicators, isCurrent: status == .fresh,
                        layout: .twoLines, showsCountdown: false
                    )
                }
            } else {
                Text("No live limits reported.").font(.caption).foregroundStyle(Self.secondaryText)
            }
            if viewModel.showExtraUsageIndicators, let snapshot, let extraUsage = snapshot.extraUsage, snapshot.isBillingExtraUsage {
                ExtraUsageRow(extraUsage: extraUsage, capResetsAt: snapshot.extraUsageCapResetsAt)
            }
            if let summary = viewModel.providerSummary(for: provider) {
                Text(summary).font(.caption).foregroundStyle(Self.secondaryText)
            }
        }
    }

    // MARK: - Actions

    private func showDetails(for provider: Provider) {
        selectedTab = .provider(provider)
        openMainWindow()
    }

    private func openMainWindow() {
        openWindow(id: Constants.mainWindowID)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refresh() {
        let tapped = Date()
        if let last = lastRefreshTap, tapped.timeIntervalSince(last) < uiThrottle { return }
        lastRefreshTap = tapped
        Task { await viewModel.refresh(force: true) }
    }

    /// Settings in the main window, through the same route as the status item menu,
    /// which also brings the window in front of other apps.
    private func openSettings() {
        NotificationCenter.default.post(name: .showSettings, object: nil)
    }

    /// The popover is its own key window, so the app menu's ⌘Q does not reach it.
    @ViewBuilder
    private var closeWindowShortcut: some View {
        if commandQClosesWindow {
            Button("Close Window") {
                AppDelegate.closeMainWindows()
            }
            .keyboardShortcut("q", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: - States

    private func errorSection(error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Error", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(error)
                .font(.footnote)
                .foregroundStyle(Self.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if viewModel.isClaudeTokenExpired {
                PausedClaudeActions()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var noUsageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("No usage data", systemImage: "chart.bar.xaxis")
            Text("Usage limits will appear when a connected provider reports a new window.")
                .font(.footnote)
                .foregroundStyle(Self.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var noProvidersSection: some View {
        ContentUnavailableView {
            Label("No Usage Yet", systemImage: "switch.2")
                .foregroundStyle(Self.secondaryText)
        } description: {
            Text("Turn on a provider or allow access to its data in Settings.")
                .foregroundStyle(Self.secondaryText)
        } actions: {
            Button("Open Settings") {
                selectedTab = .settings(.providers)
                openMainWindow()
            }
        }
    }

    private var loadingSection: some View {
        HStack {
            Spacer()
            ProgressView()
            Text("Loading…")
                .font(.callout)
                .foregroundStyle(Self.secondaryText)
            Spacer()
        }
        .padding(.vertical, 40)
    }

    // Restore with the updater integration for a future direct-distribution build.
    /*
    private var updateBanner: some View {
        HStack {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(.white)
            Text("Update Available")
                .font(.callout)
                .fontWeight(.medium)
                .foregroundStyle(.white)
            Spacer()
            Button("View") {
                updaterController.checkForUpdates()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange))
    }
    */

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            Button("Open \(Constants.appDisplayName)", action: openMainWindow)
                .foregroundStyle(Color.primary)
            Spacer()
            if let age = viewModel.limitsAge(now: now) {
                Text("Updated \(age)")
                    .font(.caption)
                    .foregroundStyle(Self.secondaryText)
                    .lineLimit(1)
            }
            Button(action: refresh) {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .opacity(isRefreshing ? 0 : 1)
                    .overlay {
                        if isRefreshing { ProgressView().controlSize(.mini) }
                    }
            }
            .labelStyle(.iconOnly)
            .accessibilityLabel(isRefreshing ? "Updating" : "Refresh")
            .help(viewModel.refreshHelpText(now: now))
            .keyboardShortcut("r", modifiers: .command)
            .disabled(isRefreshing)
            Menu {
                Button("Settings…", action: openSettings)
                    .keyboardShortcut(",", modifiers: .command)
                Divider()
                quitButton
            } label: {
                Label("More actions", systemImage: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .labelStyle(.iconOnly)
            .fixedSize()
            .help("More actions")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// ⌘Q quits unless the setting gives it to Close Window (see `closeWindowShortcut`).
    @ViewBuilder
    private var quitButton: some View {
        let quit = Button("Quit") { NSApplication.shared.terminate(nil) }
        if commandQClosesWindow {
            quit
        } else {
            quit.keyboardShortcut("q", modifiers: .command)
        }
    }

    private var isRefreshing: Bool {
        viewModel.isLoading || viewModel.isLoadingTokenUsage
    }
}

// MARK: - Refresh tooltip

extension UsageViewModel {
    /// "Updated 2m ago. Next update in 3m.", for the refresh buttons in the popover and window.
    func refreshHelpText(now: Date) -> String {
        Self.refreshHelpText(
            updated: displayedFetchDate(now: now).map { DateFormatters.relativeDescription(from: $0, to: now) },
            nextRefresh: refreshInterval == .manual ? nil : RefreshCountdown.text(until: nextScheduledRefresh, now: now)
        )
    }

    /// `nextRefresh` is `RefreshCountdown`'s "next in 3m".
    nonisolated static func refreshHelpText(updated: String?, nextRefresh: String?) -> String {
        var sentences: [String] = []
        if let updated {
            sentences.append("Updated \(updated).")
        }
        if let nextRefresh {
            let interval = nextRefresh.hasPrefix("next ") ? String(nextRefresh.dropFirst("next ".count)) : nextRefresh
            sentences.append("Next update \(interval).")
        }
        return sentences.isEmpty ? "Refresh usage" : sentences.joined(separator: " ")
    }
}

#Preview {
    MenuBarView()
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
        // .environmentObject(UpdaterController())
}

#if DEBUG
#Preview("Popover · sample data") {
    MenuBarView()
        .environment(usageDashboardPreviewModel())
}
#endif
#endif
