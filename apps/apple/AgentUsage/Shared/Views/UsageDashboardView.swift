//
//  UsageDashboardView.swift
//  AgentUsage
//
//  The Usage screen: the verdict on top, then every provider's limits. The Mac
//  window and iPad show a grouped form, one section per provider; iPhone shows a list with the
//  tightest provider open and the rest as one-line summaries.
//

import SwiftUI
import AgentUsageKit

struct UsageDashboardView: View {
    @Environment(UsageViewModel.self) private var viewModel
    #if os(iOS)
    @Environment(ProStore.self) private var proStore
    @Environment(\.presentProPaywall) private var presentProPaywall
    #endif
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #else
    @AppStorage("selectedMainWindowTab") private var selectedTab: NavigationTarget = .section(.dashboard)
    #endif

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
            #if os(iOS)
            if sizeClass == .compact {
                compact(snapshots, now: now)
            } else {
                wide(snapshots, now: now)
            }
            #else
            wide(snapshots, now: now)
            #endif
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

    private func verdict(_ snapshots: [ProviderUsageSnapshot], now: Date) -> some View {
        VerdictView(
            verdict: UsageCalculations.verdict(for: snapshots, asOf: now),
            now: now,
            showExtraUsage: viewModel.showExtraUsageIndicators
        )
    }

    // MARK: - Wide (Mac window, iPad)

    /// A grouped form, like Settings and provider detail: the verdict, then one
    /// section per provider, with the update footer under the last one.
    private func wide(_ snapshots: [ProviderUsageSnapshot], now: Date) -> some View {
        let lastTokenOnly = tokenOnlyProviders.last
        let lastSnapshot = lastTokenOnly == nil ? snapshots.last?.provider : nil

        return Form {
            #if os(iOS)
            if showsOfflineBanner {
                Section {
                    offlineBanner
                }
            }
            #endif

            Section {
                verdict(snapshots, now: now)
            }

            ForEach(snapshots) { snapshot in
                Section {
                    limitRows(snapshot, now: now)
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        ProviderPaceHeader(provider: snapshot.provider, planName: snapshot.planName)
                        freshnessCaption(for: snapshot, now: now)
                    }
                    .textCase(nil)
                } footer: {
                    if snapshot.provider == lastSnapshot {
                        footer(now: now)
                    }
                }
            }

            ForEach(tokenOnlyProviders, id: \.self) { provider in
                Section {
                    Text("No live limits. Token use and cost are on Spend.")
                        .foregroundStyle(.secondary)
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        ProviderPaceHeader(provider: provider)
                        let status = viewModel.status(for: provider, now: now)
                        if status != .fresh {
                            ProviderFreshnessCaption(status: status, fetchedAt: nil, now: now)
                                .padding(.leading, 28)
                        }
                    }
                    .textCase(nil)
                } footer: {
                    if provider == lastTokenOnly {
                        footer(now: now)
                    }
                }
            }
        }
        .formStyle(.grouped)
        #if os(iOS)
        .refreshable {
            await viewModel.refresh(force: true)
        }
        #endif
    }

    // MARK: - Compact (iPhone)

    #if os(iOS)
    private func compact(_ snapshots: [ProviderUsageSnapshot], now: Date) -> some View {
        let expanded = expandedSnapshot(snapshots, now: now)
        let others = snapshots.filter { $0.provider != expanded.provider }

        return List {
            if showsOfflineBanner {
                Section {
                    offlineBanner
                }
            }

            Section {
                NavigationLink {
                    ProviderDetailView(provider: expanded.provider)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        ProviderPaceHeader(provider: expanded.provider, planName: expanded.planName)
                        freshnessCaption(for: expanded, now: now)
                    }
                }
                limitRows(expanded, now: now)
            } header: {
                // A section header rather than a clear row: a row clipped the
                // leading edge of the second line.
                verdict(snapshots, now: now)
                    .textCase(nil)
                    .padding(.bottom, 12)
            } footer: {
                if others.isEmpty {
                    footer(now: now)
                }
            }

            if !others.isEmpty {
                Section {
                    ForEach(others) { snapshot in
                        NavigationLink {
                            ProviderDetailView(provider: snapshot.provider)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                ProviderPaceSummary(snapshot: snapshot, now: now)
                                freshnessCaption(for: snapshot, now: now)
                            }
                        }
                    }
                } footer: {
                    footer(now: now)
                }
            }
        }
        .refreshable {
            await viewModel.refresh(force: true)
        }
    }

    /// The verdict's provider, or else the one whose tightest window is fullest.
    private func expandedSnapshot(_ snapshots: [ProviderUsageSnapshot], now: Date) -> ProviderUsageSnapshot {
        switch UsageCalculations.verdict(for: snapshots, asOf: now) {
        case let .runsOutEarly(provider, _, _), let .limitReached(provider, _):
            if let match = snapshots.first(where: { $0.provider == provider }) { return match }
        case .allClear, .noData:
            break
        }
        let fullest = snapshots.max { lhs, rhs in
            let left = UsageCalculations.tightestWindow(in: lhs, asOf: now)?.utilization ?? -1
            let right = UsageCalculations.tightestWindow(in: rhs, asOf: now)?.utilization ?? -1
            if left != right { return left < right }
            // Equal: keep the earlier provider in the fixed order.
            return sortIndex(lhs.provider) > sortIndex(rhs.provider)
        }
        return fullest ?? snapshots[0]
    }
    #endif

    // MARK: - Shared pieces

    @ViewBuilder
    private func limitRows(_ snapshot: ProviderUsageSnapshot, now: Date) -> some View {
        ForEach(snapshot.windows) { window in
            UsageRowView(
                title: window.limitName,
                usage: window,
                now: now,
                showExtraUsage: viewModel.showExtraUsageIndicators
            )
        }
        if viewModel.showExtraUsageIndicators, let extraUsage = snapshot.extraUsage {
            ExtraUsageRow(extraUsage: extraUsage, capResetsAt: snapshot.extraUsageCapResetsAt)
        }
    }

    /// Lines up with the provider name, past the 20 pt icon.
    @ViewBuilder
    private func freshnessCaption(for snapshot: ProviderUsageSnapshot, now: Date) -> some View {
        let status = viewModel.status(for: snapshot.provider, now: now)
        if status != .fresh {
            ProviderFreshnessCaption(status: status, fetchedAt: snapshot.fetchedAt, now: now)
                .padding(.leading, 28)
        }
    }

    /// Mac: "Updated 2 min. ago. Next update in 3m." iOS: "From your Mac, 2 min. ago".
    @ViewBuilder
    private func footer(now: Date) -> some View {
        #if os(macOS)
        if viewModel.isLoading || viewModel.isLoadingTokenUsage {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Updating…")
            }
        } else if let fetchedAt = viewModel.displayedFetchDate(now: now) {
            Text(macFooterText(fetchedAt: fetchedAt, now: now))
        }
        #else
        VStack(alignment: .leading, spacing: 6) {
            if let syncedAt = viewModel.lastSyncedAt {
                Text("From your Mac, \(DateFormatters.relativeDescription(from: syncedAt, to: now))")
            }
            if let note = newerProvidersNote {
                Text(note)
            }
        }
        #endif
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

    #if os(macOS)
    private func macFooterText(fetchedAt: Date, now: Date) -> String {
        let updated = "Updated \(DateFormatters.relativeDescription(from: fetchedAt, to: now))."
        // RefreshCountdown words it "next in 3m"; the footer leads with "Next update".
        guard let countdown = RefreshCountdown.text(until: viewModel.nextScheduledRefresh, now: now),
              countdown.hasPrefix("next ") else { return updated }
        return "\(updated) Next update \(countdown.dropFirst("next ".count))."
    }
    #endif

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        #if os(macOS)
        ToolbarItem {
            Button {
                Task { await viewModel.refresh(force: true) }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(viewModel.isLoading)
            .keyboardShortcut("r", modifiers: .command)
            .help("Refresh usage data")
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
    /// On iOS 26 the tab-bar sync accessory already says offline, on every tab.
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

    /// Whether the iOS 26 tab-bar sync accessory is on screen. Regular width uses
    /// the sidebar, which has no accessory.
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
            fetchedAt: now
        ),
        ProviderUsageSnapshot(
            provider: .grok,
            windows: [window("grokWeekly", "Weekly limit", 100, elapsed: 0.69, hours: 168)],
            planName: "SuperGrok",
            fetchedAt: now.addingTimeInterval(-1080)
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
    .environment(usageDashboardPreviewModel())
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
