//
//  UsageDashboardView.swift
//  AgentUsage
//
//  The Usage screen: the verdict on top, then every provider's limits. The Mac
//  window and iPad show a grid of provider cards; iPhone shows a list with the
//  tightest provider open and the rest as one-line summaries.
//

import SwiftUI
import AgentUsageKit

struct UsageDashboardView: View {
    @Environment(UsageViewModel.self) private var viewModel
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var isShowingLiveActivity = false
    #endif

    /// Below this width, two cards no longer fit a row's name, value and reset
    /// text on one line each, so the grid drops to one column.
    private let twoColumnWidth: CGFloat = 620
    @State private var isWide = true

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
        .navigationTitle(Constants.appDisplayName)
        .sheet(isPresented: $isShowingLiveActivity) {
            liveActivitySheet
        }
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

    private func wide(_ snapshots: [ProviderUsageSnapshot], now: Date) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                #if os(iOS)
                if showsOfflineBanner {
                    offlineBanner
                }
                #endif

                verdict(snapshots, now: now)

                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 16, alignment: .top),
                        count: isWide ? 2 : 1
                    ),
                    spacing: 16
                ) {
                    ForEach(snapshots) { snapshot in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 14) {
                                limitRows(snapshot, now: now)
                            }
                            .padding(.top, 4)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                ProviderPaceHeader(provider: snapshot.provider, planName: snapshot.planName)
                                freshnessCaption(for: snapshot, now: now)
                            }
                        }
                        .accessibilityElement(children: .contain)
                    }
                    ForEach(tokenOnlyProviders, id: \.self) { provider in
                        GroupBox {
                            Text("No live limits. Token use and cost are on Spend.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                        } label: {
                            ProviderPaceHeader(provider: provider)
                        }
                        .accessibilityElement(children: .contain)
                    }
                }

                footer(now: now)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= twoColumnWidth
        } action: { isWide = $0 }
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
                title: window.displayName,
                usage: window,
                now: now,
                showExtraUsage: viewModel.showExtraUsageIndicators
            )
        }
        if viewModel.showExtraUsageIndicators, let extraUsage = snapshot.extraUsage {
            ExtraUsageRow(extraUsage: extraUsage, now: now)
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
        if let syncedAt = viewModel.lastSyncedAt {
            Text("From your Mac, \(DateFormatters.relativeDescription(from: syncedAt, to: now))")
        }
        #endif
    }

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
        // Keeps the Live Activity controls one tap away until they move into a
        // toolbar menu of their own.
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                isShowingLiveActivity = true
            } label: {
                Label(
                    "Pin to Lock Screen",
                    systemImage: viewModel.liveActivityManager.isRunning ? "pin.fill" : "pin"
                )
            }
        }
        #endif
    }

    #if os(iOS)
    private var liveActivitySheet: some View {
        NavigationStack {
            ScrollView {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    LiveActivityControlCard(
                        manager: viewModel.liveActivityManager,
                        snapshots: viewModel.availableProviderSnapshots,
                        now: context.date
                    )
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Live Activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isShowingLiveActivity = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
    #endif

    // MARK: - Offline banner (before iOS 26)

    #if os(iOS)
    /// On iOS 26 the tab-bar sync accessory already says offline, on every tab.
    private var showsOfflineBanner: Bool {
        guard viewModel.isOffline else { return false }
        if #available(iOS 26, *) { return false }
        return true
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
                        Text(error)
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

    private var isLoadingState: Bool {
        #if os(iOS)
        viewModel.isLoading || viewModel.isRefreshingContinuitySync
        #else
        // The Mac shows loading until the first fetch fails or a provider reports.
        viewModel.errorMessage == nil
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
        ProgressView("Loading usage data…")
            .padding(40)
        #endif
    }
}

// MARK: - Freshness caption

/// Why a provider's numbers are not live, under its name: "Rate limited, updated
/// 18 min. ago". Neutral grey with its own symbol, never a pace colour.
struct ProviderFreshnessCaption: View {
    let status: ProviderStatus
    let fetchedAt: Date?
    var now: Date = Date()

    var body: some View {
        // An HStack, not a Label, so a List row does not indent it as a row icon.
        HStack(spacing: 4) {
            Image(systemName: status.freshnessSymbolName)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help(status.detail(fetchedAt: fetchedAt, now: now))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
        .accessibilityHint(status.detail(fetchedAt: fetchedAt, now: now))
    }

    private var text: String {
        guard let fetchedAt else { return status.title }
        return "\(status.title), updated \(DateFormatters.relativeDescription(from: fetchedAt, to: now))"
    }
}

extension ProviderStatus {
    /// Outline symbols that don't read as pace: the triangle and the filled
    /// cross belong to "Runs out early" and "Limit reached".
    var freshnessSymbolName: String {
        switch self {
        case .fresh: "checkmark.circle"
        case .cached: "clock.arrow.circlepath"
        case .offline: "wifi.slash"
        case .rateLimited: "hourglass"
        case .serviceDown: "exclamationmark.icloud"
        case .failed: "xmark.circle"
        }
    }
}

// MARK: - Extra usage

/// Extra usage, one design everywhere: dollars of the cap, a plum bar (spend,
/// not pace), and one caption.
struct ExtraUsageRow: View {
    let extraUsage: ExtraUsageCost
    var now: Date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Extra usage")
                    .font(.subheadline)
                Spacer()
                Text(valueText)
                    .font(.headline)
                    .monospacedDigit()
            }
            ProgressView(value: min(extraUsage.used, max(extraUsage.limit, 0)), total: max(extraUsage.limit, 1)) {
                Text("Extra usage")
            }
            .labelsHidden()
            .tint(AgentUsageColors.extraUsageAccent)
            Text("Billed after a limit is reached. Cap resets \(capResetText).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Extra usage")
        .accessibilityValue(valueText)
    }

    /// "$12.40 of $50": the cap drops its cents when it has none.
    private var valueText: String {
        let style = FloatingPointFormatStyle<Double>.Currency(code: extraUsage.currencyCode).presentation(.narrow)
        let limitStyle = extraUsage.limit.rounded() == extraUsage.limit ? style.precision(.fractionLength(0)) : style
        return "\(extraUsage.used.formatted(style)) of \(extraUsage.limit.formatted(limitStyle))"
    }

    /// The monthly cap resets on the first of next month: "1 Jan".
    private var capResetText: String {
        let calendar = Calendar.current
        let startOfMonth = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let next = calendar.date(byAdding: .month, value: 1, to: startOfMonth) ?? now
        return next.formatted(.dateTime.day().month(.abbreviated))
    }
}

// MARK: - Previews

#if DEBUG
/// A view model loaded from a throwaway defaults suite holding cached snapshots,
/// so the preview shows cards instead of the loading state.
@MainActor
private func usageDashboardPreviewModel() -> UsageViewModel {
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
    return UsageViewModel(credentialProvider: MacOSCredentialService(), defaults: defaults)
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
        ExtraUsageRow(extraUsage: ExtraUsageCost(used: 12.40, limit: 50, currencyCode: "USD"), now: now)
    }
    .padding()
    .frame(width: 360)
}
#endif
