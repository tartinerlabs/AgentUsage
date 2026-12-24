//
//  UsageDashboardView.swift
//  AgentUsage
//
//  Shared overview for the Mac window, iPad and iPhone.
//

import SwiftUI
import AgentUsageKit

struct UsageDashboardView: View {
    @Environment(UsageViewModel.self) private var viewModel
    #if os(iOS)
    @Environment(ProStore.self) private var proStore
    @Environment(\.presentProPaywall) private var presentProPaywall
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @AppStorage("selectedMainWindowTab") private var selectedTab: NavigationTarget = .section(.dashboard)

    var body: some View {
        // Reset times and countdowns are minute-granularity.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            content(now: context.date)
        }
        .toolbar { toolbarContent }
        .task {
            await viewModel.initializeIfNeeded()
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let snapshots = orderedSnapshots
        if snapshots.isEmpty && tokenOnlyProviders.isEmpty {
            stateView
        } else {
            overview(snapshots, now: now)
        }
    }

    /// Providers in a fixed order, so cards and rows don't move between refreshes.
    private var orderedSnapshots: [ProviderUsageSnapshot] {
        viewModel.availableProviderSnapshots.sorted {
            sortIndex($0.provider) < sortIndex($1.provider)
        }
    }

    /// Mac providers with local token or effort detail but no live limits, such
    /// as Codex signed out of its API but still writing logs.
    private var tokenOnlyProviders: [Provider] {
        #if os(macOS)
        let withSnapshots = Set(viewModel.availableProviderSnapshots.map(\.provider))
        return viewModel.availableProviders
            .filter { !withSnapshots.contains($0) }
            .sorted { sortIndex($0) < sortIndex($1) }
        #else
        return []
        #endif
    }

    private func sortIndex(_ provider: Provider) -> Int {
        Provider.allCases.firstIndex(of: provider) ?? Provider.allCases.count
    }

    // MARK: - Overview

    /// A grouped form on every platform: the headline, then each provider's plan, limits, cost
    /// and banked resets. How old they are is under the title.
    private func overview(_ snapshots: [ProviderUsageSnapshot], now: Date) -> some View {
        Form {
            #if os(iOS)
            if showsOfflineBanner {
                Section { offlineBanner }
            }
            #endif

            if !snapshots.isEmpty {
                Section {
                    #if os(macOS)
                    UsageOutlook(snapshots: snapshots, now: now, font: .title2)
                    #else
                    UsageOutlook(snapshots: snapshots, now: now)
                    #endif
                }
            }

            ForEach(snapshots) { snapshot in
                Section {
                    limitRows(snapshot, now: now)
                } header: {
                    providerHeader(snapshot.provider, snapshot: snapshot, now: now)
                } footer: {
                    providerSummary(snapshot.provider, now: now)
                }
            }

            ForEach(tokenOnlyProviders, id: \.self) { provider in
                Section {
                    Text("No live limits. Token use and cost are on Spend.")
                        .foregroundStyle(.secondary)
                } header: {
                    providerHeader(provider, snapshot: nil, now: now)
                } footer: {
                    providerSummary(provider, now: now)
                }
            }

            #if os(iOS)
            if !Self.hasSubtitle, let age = viewModel.limitsAge(now: now) {
                Section {} footer: { Text("From your Mac, \(age)") }
            }
            if let newerProvidersNote {
                Section {} footer: { Text(newerProvidersNote) }
            }
            #endif
        }
        .formStyle(.grouped)
        .readableFormWidth()
        .modifier(LimitsAgeSubtitle(age: viewModel.limitsAge(now: now)))
        #if os(iOS)
        .refreshable { await viewModel.refresh(force: true) }
        #endif
    }

    @ViewBuilder
    private func limitRows(_ snapshot: ProviderUsageSnapshot, now: Date) -> some View {
        let isCurrent = viewModel.status(for: snapshot.provider, now: now) == .fresh
        if snapshot.windows.isEmpty {
            Text("No live limits reported.")
                .foregroundStyle(.secondary)
        }
        ForEach(snapshot.windows) { window in
            UsageRowView(
                title: window.shortLimitName,
                usage: window,
                provider: snapshot.provider,
                now: now,
                showExtraUsage: viewModel.showExtraUsageIndicators,
                isCurrent: isCurrent,
                layout: Self.rowLayout,
                showsCountdown: false
            )
        }
        if viewModel.showExtraUsageIndicators, let extraUsage = snapshot.extraUsage, snapshot.isBillingExtraUsage {
            ExtraUsageRow(extraUsage: extraUsage, capResetsAt: snapshot.extraUsageCapResetsAt)
        }
    }

    #if os(macOS)
    private static let rowLayout = UsageRowView.Layout.oneLine
    #else
    private static let rowLayout = UsageRowView.Layout.stacked

    /// iOS 26 puts how old the limits are under the title; earlier versions put it last.
    private static var hasSubtitle: Bool {
        if #available(iOS 26, *) { true } else { false }
    }
    #endif

    @ViewBuilder
    private func providerSummary(_ provider: Provider, now: Date) -> some View {
        if let summary = viewModel.providerSummary(for: provider, now: now) {
            Text(summary)
        }
    }

    /// Opens the provider's page. Says why its limits are not live only when they aren't.
    private func providerHeader(_ provider: Provider, snapshot: ProviderUsageSnapshot?, now: Date) -> some View {
        let status = viewModel.status(for: provider, now: now)
        return VStack(alignment: .leading, spacing: 2) {
            providerLink(provider, planName: snapshot?.planName)
                .buttonStyle(.plain)
                .foregroundStyle(Color.primary)
                .help("Show \(provider.displayName) details")
                .accessibilityAddTraits(.isHeader)
            if status != .fresh {
                // Lines up with the provider name, past the 20 pt icon.
                ProviderFreshnessCaption(status: status, fetchedAt: snapshot?.fetchedAt, now: now)
                    .padding(.leading, 28)
            }
        }
        .textCase(nil)
    }

    @ViewBuilder
    private func providerLink(_ provider: Provider, planName: String?) -> some View {
        #if os(iOS)
        if sizeClass == .compact {
            NavigationLink {
                ProviderDetailView(provider: provider)
            } label: {
                providerLabel(provider, planName: planName)
            }
        } else {
            Button { selectedTab = .provider(provider) } label: { providerLabel(provider, planName: planName) }
        }
        #else
        Button { selectedTab = .provider(provider) } label: { providerLabel(provider, planName: planName) }
        #endif
    }

    private func providerLabel(_ provider: Provider, planName: String?) -> some View {
        HStack {
            ProviderPaceHeader(provider: provider, planName: planName)
            Spacer()
            Image(systemName: "chevron.forward")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        #if os(iOS)
        .frame(minHeight: 44)
        #endif
        .contentShape(Rectangle())
    }

    #if os(iOS)
    /// Newer providers that are missing while every Mac sharing usage may be
    /// too old to report them. iPhone can't tell which providers someone
    /// uses, so the note asks; one up-to-date Mac silences it.
    private var newerProvidersNote: String? {
        let shown = Set(orderedSnapshots.map(\.provider)).union(tokenOnlyProviders)
        let missing = ContinuityFeature.newerProviderList.filter {
            !shown.contains($0) && !ProviderSettings.unshippedProviders.contains($0)
        }
        let behind = viewModel.deviceLedgers.filter {
            viewModel.featuresNeedingUpdate(on: $0).contains(.newerProviders)
        }
        guard !missing.isEmpty, !behind.isEmpty,
              !viewModel.deviceLedgers.contains(where: { $0.supports(.newerProviders) })
        else { return nil }
        let names = missing.map(\.displayName).formatted(.list(type: .or))
        let pronoun = missing.count == 1 ? "It needs" : "They need"
        return "Not seeing \(names)? \(pronoun) the latest \(Constants.appDisplayName) on your Mac."
    }
    #endif

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        #if os(macOS)
        ToolbarItem {
            // The tooltip says how old the limits are, so it follows the minute.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Button {
                    Task { await viewModel.refresh(force: true) }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(viewModel.isLoading)
                .keyboardShortcut("r", modifiers: .command)
                .help(viewModel.refreshHelpText(now: context.date))
            }
        }
        #else
        ToolbarItem(placement: .topBarTrailing) {
            // The subtitles carry pace words, which change by the minute.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                LiveActivityPinMenu(
                    manager: viewModel.liveActivityManager,
                    snapshots: viewModel.availableProviderSnapshots,
                    now: context.date,
                    isProUnlocked: proStore.isUnlocked,
                    onUnlock: { presentProPaywall(.pinMenu) }
                )
            }
        }
        #endif
    }

    // MARK: - Offline banner (before iOS 26)

    #if os(iOS)
    /// On iOS 26 the tab-bar sync accessory appears when offline, on every tab.
    /// Regular width uses the sidebar, which has no accessory, so it keeps the banner.
    private var showsOfflineBanner: Bool {
        viewModel.isOffline && !showsSyncAccessory
    }

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Offline Mode")
                    .font(.subheadline)
                    .fontWeight(.medium)
                if let lastUpdate = viewModel.timeSinceLastUpdate {
                    Text("Last updated \(lastUpdate)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Offline mode")
        .accessibilityValue(viewModel.timeSinceLastUpdate.map { "Last updated \($0)" } ?? "")
    }
    #endif

    // MARK: - Loading, empty, error and waiting states

    @ViewBuilder
    private var stateView: some View {
        ScrollView {
            Group {
                if viewModel.isNoUsageData {
                    ContentUnavailableView(
                        "No Usage Data",
                        systemImage: "chart.bar.xaxis",
                        description: Text("Usage limits will appear when a connected provider reports a new window.")
                    )
                } else if viewModel.status(for: .claude) == .renewingLogin {
                    ProgressView("Renewing Claude Code’s login…")
                        .padding(40)
                } else if isLoadingState {
                    ProgressView("Loading usage data…")
                        .padding(40)
                } else if let error = viewModel.errorMessage {
                    ContentUnavailableView {
                        Label("Unable to Load Usage", systemImage: "exclamationmark.triangle.fill")
                    } description: {
                        // The tab-bar sync accessory already gives the reason.
                        if !showsSyncAccessory {
                            Text(error)
                        }
                    } actions: {
                        #if os(macOS)
                        if viewModel.isClaudeTokenExpired {
                            PausedClaudeActions()
                        }
                        #endif
                        Button("Retry") {
                            Task { await viewModel.refresh(force: true) }
                        }
                    }
                } else {
                    waitingView
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
        }
        #if os(iOS)
        .refreshable {
            await viewModel.refresh(force: true)
        }
        #endif
    }

    /// Whether the iOS 26 tab-bar sync accessory says what is wrong with syncing. Regular
    /// width uses the sidebar, which has no accessory.
    private var showsSyncAccessory: Bool {
        #if os(iOS)
        if #available(iOS 26, *), sizeClass == .compact { return true }
        #endif
        return false
    }

    private var isLoadingState: Bool {
        #if os(iOS)
        viewModel.isLoading || viewModel.isRefreshingContinuitySync
        #else
        // The Mac shows loading until the first Claude fetch fails or a provider
        // reports. Only Claude sets errorMessage, so with Claude off this would
        // spin forever; show the empty state instead.
        viewModel.isProviderEnabled(.claude) && viewModel.errorMessage == nil
        #endif
    }

    @ViewBuilder
    private var waitingView: some View {
        #if os(iOS)
        ContentUnavailableView {
            Label("Waiting for Usage", systemImage: "laptopcomputer.and.iphone")
        } description: {
            Text("Open Agent Usage on your Mac to share the latest provider snapshots through iCloud.")
        } actions: {
            Button("Check Again") {
                Task { await viewModel.refreshContinuitySync() }
            }
            .buttonStyle(.borderedProminent)
            Button("Setup Guide") {
                NotificationCenter.default.post(name: .showOnboarding, object: nil)
            }
        }
        #else
        ContentUnavailableView {
            Label("No Usage Yet", systemImage: "switch.2")
        } description: {
            if let providerErrorsText {
                Text(providerErrorsText)
            } else {
                Text("Turn on a provider or allow access to its data in Settings.")
            }
        } actions: {
            Button("Open Settings") {
                selectedTab = .settings(.providers)
            }
            .buttonStyle(.borderedProminent)
            Button("Retry") {
                Task { await viewModel.refresh(force: true) }
            }
        }
        #endif
    }

    #if os(macOS)
    /// Why enabled providers returned nothing, one line each, if any fetch failed.
    private var providerErrorsText: String? {
        let lines = Provider.allCases.compactMap { provider in
            viewModel.isProviderEnabled(provider)
                ? viewModel.providerErrors[provider].map { "\(provider.displayName): \($0)" }
                : nil
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
    #endif
}

/// How old the limits are, under the screen's title. iOS has the subtitle from 26.
private struct LimitsAgeSubtitle: ViewModifier {
    let age: String?

    func body(content: Content) -> some View {
        #if os(macOS)
        content.navigationSubtitle(age.map { "Updated \($0)" } ?? "")
        #else
        if #available(iOS 26, *) {
            content.navigationSubtitle(age.map { "From your Mac, \($0)" } ?? "")
        } else {
            content
        }
        #endif
    }
}

// MARK: - Previews

#if DEBUG
/// A view model loaded from a throwaway defaults suite holding cached snapshots,
/// so the preview shows cards instead of the loading state.
@MainActor
func usageDashboardPreviewModel() -> UsageViewModel {
    let defaults = UserDefaults(suiteName: "UsageDashboardViewPreview")!
    let now = Date()
    func window(_ id: UsageWindowID, _ name: String, _ utilization: Double, elapsed: Double, hours: Double) -> UsageWindow {
        let duration = hours * 3600
        return UsageWindow(
            utilization: utilization,
            resetsAt: now.addingTimeInterval(duration * (1 - elapsed)),
            windowID: id,
            displayName: name,
            totalDuration: duration
        )
    }
    let snapshots = [
        ProviderUsageSnapshot(
            provider: .claude,
            windows: [
                window("session", "Current session", 82, elapsed: 0.61, hours: 5),
                window("opus", "All models", 44, elapsed: 0.57, hours: 168),
            ],
            extraUsage: ExtraUsageCost(used: 12.40, limit: 50, currencyCode: "USD"),
            planName: "Max 20x",
            fetchedAt: now
        ),
        ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                window("codexFiveHour", "5-hour limit", 12, elapsed: 0.4, hours: 5),
                window("codexWeekly", "Weekly limit", 31, elapsed: 0.74, hours: 168),
            ],
            planName: "Pro",
            rateLimitResetCredits: RateLimitResetCredits(availableCount: 1, expirations: [now.addingTimeInterval(20 * 3_600)]),
            fetchedAt: now
        ),
    ]
    UsageSnapshotStore(defaults: defaults).save(
        snapshot: nil,
        planType: "Max 20x",
        providerSnapshots: snapshots,
        fetchedAt: now
    )
    #if os(macOS)
    return UsageViewModel(credentialProvider: PreviewCredentialProvider(), defaults: defaults)
    #else
    return UsageViewModel(defaults: defaults)
    #endif
}

#Preview("Usage") {
    NavigationStack {
        UsageDashboardView()
    }
    .environment(ScreenshotMode.makeViewModel())
    #if os(macOS)
    .frame(width: 900, height: 640)
    #else
    .environment(ProStore())
    #endif
}

#Preview("Freshness and extra usage") {
    let now = Date()
    VStack(alignment: .leading, spacing: 12) {
        ProviderFreshnessCaption(status: .cached, fetchedAt: now.addingTimeInterval(-1080), now: now)
        ProviderFreshnessCaption(status: .offline, fetchedAt: now.addingTimeInterval(-1080), now: now)
        ProviderFreshnessCaption(status: .rateLimited(until: now.addingTimeInterval(2520)), fetchedAt: now.addingTimeInterval(-1080), now: now)
        ProviderFreshnessCaption(status: .serviceDown, fetchedAt: now.addingTimeInterval(-1080), now: now)
        ProviderFreshnessCaption(status: .failed(message: "Sign in again with the Grok CLI."), fetchedAt: now.addingTimeInterval(-1080), now: now)
        Divider()
        ExtraUsageRow(extraUsage: ExtraUsageCost(used: 12.40, limit: 50, currencyCode: "USD"), capResetsAt: now.addingTimeInterval(1_900_000))
    }
    .padding()
    .frame(width: 360)
}
#endif
