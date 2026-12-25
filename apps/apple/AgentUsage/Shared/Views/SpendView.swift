//
//  SpendView.swift
//  AgentUsage
//
//  What token use would cost at API list prices (not the subscription fee): "Usage from" first (it filters everything
//  beneath it), then the period, total and chart, each provider's share, and
//  the year in review when one exists. The Mac adds 90 days, 180 days and
//  12 months from its own logs; iPhone and iPad stop at the 30 days that
//  ledgers carry.
//

import AgentUsageKit
import Charts
import SwiftUI

struct SpendView: View {
    @Environment(UsageViewModel.self) private var viewModel
    @State private var period: UsagePeriod = .last30Days
    /// The date under the finger or pointer on the chart.
    @State private var selection: Date?
    #if os(macOS)
    @State private var wrapped: WrappedSummary?
    @State private var isLoadingHistory = false
    #else
    @Environment(\.presentProPaywall) private var presentProPaywall
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private static let usd = FloatingPointFormatStyle<Double>.Currency(code: "USD").presentation(.narrow)
    private static let usdWhole = usd.precision(.fractionLength(0))

    /// Pushed by value so the split view's detail path holds it, and picking
    /// another sidebar row can pop it.
    private enum Destination: Hashable {
        case wrapped
    }

    var body: some View {
        content
            .navigationDestination(for: Destination.self) { _ in
                wrappedDestination
            }
            .navigationTitle("Spend")
            .onChange(of: period) { selection = nil }
            #if os(iOS)
            .navigationBarTitleDisplayMode(sizeClass == .compact ? .large : .inline)
            #else
            .task(id: period) {
                if period.isThisMacOnly {
                    isLoadingHistory = true
                    await viewModel.loadLocalSpendHistory(days: UsagePeriod.lastYear.days)
                    isLoadingHistory = false
                }
            }
            .task {
                wrapped = await viewModel.wrappedSummary(year: Calendar.current.component(.year, from: Date()))
            }
            #endif
    }

    @ViewBuilder
    private var content: some View {
        #if os(iOS)
        if viewModel.deviceLedgers.isEmpty {
            // Scrolls so that it can be pulled to refresh.
            ScrollView {
                ContentUnavailableView(
                    "No Spend Yet",
                    systemImage: "dollarsign.circle",
                    description: Text("What your usage would cost on the API appears once your Mac shares its local usage.")
                )
                .containerRelativeFrame(.vertical)
            }
            .refreshable { await viewModel.refreshOnRequest() }
        } else {
            form
        }
        #else
        form
        #endif
    }

    private var form: some View {
        let points = points
        let buckets = SpendBucket.buckets(from: points, unit: period.spendBarUnit)
        let rows = providerRows(points: points, buckets: buckets)
        let total = rows.reduce(0) { $0 + $1.cost }
        let isLoading = isLoading(hasRows: !rows.isEmpty)
        let selected = selection.flatMap { date in buckets.last { $0.start <= date } }
        return Form {
            if viewModel.showsUsageSourcePicker {
                usageFromSection
            }
            Section {
                Picker("Period", selection: $period) {
                    ForEach(periods) { Text(title(for: $0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if isLoading {
                    ProgressView("Loading token cost…")
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selected?.costUSD ?? total, format: Self.usd)
                            .font(.largeTitle)
                            .bold()
                            .monospacedDigit()
                        // Keeps its height under the date, or the chart would move under the finger.
                        Text("What this would cost on the API. \(sourceText).")
                            .opacity(selected == nil ? 1 : 0)
                            .overlay(alignment: .topLeading) {
                                if let selected { Text(bucketTitle(selected)) }
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    chart(buckets, selected: selected)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    #if os(iOS)
                    Text("Not what you paid. Your subscription is a flat fee; this prices the same tokens at each provider's API list rates. 90 days, 180 days and 12 months are on the Mac, which keeps the full logs.")
                    #else
                    Text("Not what you paid. Your subscription is a flat fee; this prices the same tokens at each provider's API list rates.")
                    #endif
                    if let note = updateNote(for: .spend) {
                        Text(note)
                    }
                }
            }
            #if os(macOS)
            if let error = viewModel.tokenUsageError {
                tokenErrorSection(error)
            }
            #endif
            Section {
                if rows.isEmpty, !isLoading {
                    Text("No token cost recorded in this period.")
                        .foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    providerRow(row)
                }
            } header: {
                Text("By provider")
            } footer: {
                Text(byProviderFooter)
            }
            yearInReviewSection
        }
        .formStyle(.grouped)
        .readableFormWidth()
        #if os(iOS)
        .refreshable { await viewModel.refreshOnRequest() }
        #endif
    }

    // MARK: Usage from

    private var usageFromSection: some View {
        Section {
            Picker("Usage from", selection: sourceSelection) {
                ForEach(viewModel.usageSourceOptions) { option in
                    if option.isLocked {
                        Label(option.title, systemImage: "lock.fill").tag(option.selection)
                    } else {
                        Text(option.title).tag(option.selection)
                    }
                }
            }
            .pickerStyle(.menu)
            #if os(macOS)
            // Beyond 30 days it shows "This Mac", disabled, so the control
            // agrees with the total it governs.
            .disabled(period.isThisMacOnly)
            #endif
        } footer: {
            #if os(macOS)
            if period.isThisMacOnly {
                Text("Other Macs share their last 30 days, so \(period.spendTitle) covers this Mac only.")
            } else {
                Text("Also applies to effort and Year in review. Limits are the same on every Mac.")
            }
            #else
            if viewModel.usageSourceOptions.contains(where: \.isLocked) {
                Text("Other Macs and All Macs need Agent Usage Pro. Also applies to effort and Year in review. Limits are the same on every Mac.")
            } else {
                Text("Also applies to effort and Year in review. Limits are the same on every Mac.")
            }
            #endif
        }
    }

    /// Reads the effective source so a Mac that stopped publishing never leaves
    /// the picker pointing at a missing tag.
    private var sourceSelection: Binding<UsageSourceSelection> {
        Binding(
            get: {
                #if os(macOS)
                if period.isThisMacOnly { return .mac(id: viewModel.localDeviceID) }
                #endif
                return viewModel.effectiveUsageSource
            },
            set: { selection in
                #if os(iOS)
                // A locked Mac opens the paywall and the picker stays on the main Mac.
                if viewModel.isUsageSourceLocked(selection) {
                    presentProPaywall(.usageSource)
                    return
                }
                #endif
                viewModel.usageSource = selection
            }
        )
    }

    private var sourceText: String {
        #if os(macOS)
        if period.isThisMacOnly || !viewModel.showsUsageSourcePicker { return "This Mac" }
        #else
        if !viewModel.showsUsageSourcePicker { return "Your Mac" }
        #endif
        let source = viewModel.effectiveUsageSource
        return viewModel.usageSourceOptions.first { $0.selection == source }?.title ?? "All Macs"
    }

    // MARK: Period

    private var periods: [UsagePeriod] {
        #if os(macOS)
        UsagePeriod.allCases
        #else
        [.today, .last7Days, .last30Days]
        #endif
    }

    private func title(for period: UsagePeriod) -> String {
        #if os(macOS)
        period.spendTitle
        #else
        period == .today ? "Today" : "\(period.days) days"
        #endif
    }

    /// True until the first cost data arrives, so an empty period isn't read as $0.
    private func isLoading(hasRows: Bool) -> Bool {
        #if os(macOS)
        guard !hasRows else { return false }
        if period.isThisMacOnly, isLoadingHistory { return true }
        return viewModel.isLoadingTokenUsage
        #else
        // iOS reads published ledgers; there is nothing to wait for.
        return false
        #endif
    }

    /// Daily cost behind the chart, oldest first.
    private var points: [DailyTokenPoint] {
        #if os(macOS)
        if period.isThisMacOnly {
            return Array(viewModel.localSpendHistory.suffix(period.days))
        }
        #endif
        return viewModel.spendSeries(for: period)
    }

    // MARK: Chart

    /// "24 Dec 2026", "Week of 21 Dec 2026" or "December 2026".
    private func bucketTitle(_ bucket: SpendBucket) -> String {
        switch period.spendBarUnit {
        case .weekOfYear: "Week of \(bucket.start.formatted(date: .abbreviated, time: .omitted))"
        case .month: bucket.start.formatted(.dateTime.month(.wide).year())
        default: bucket.start.formatted(date: .abbreviated, time: .omitted)
        }
    }

    private func chart(_ buckets: [SpendBucket], selected: SpendBucket?) -> some View {
        Chart(buckets) { bucket in
            BarMark(
                x: .value("Date", bucket.start, unit: period.spendBarUnit),
                y: .value("Cost", bucket.costUSD)
            )
            .foregroundStyle(AgentUsageColors.usageProgress.opacity(barOpacity(bucket, selected: selected)))
            .annotation(position: .top) {
                if bucket.isPartial {
                    Text("so far")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .chartXSelection(value: $selection)
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let cost = value.as(Double.self) {
                        Text(cost, format: Self.usdWhole)
                    }
                }
            }
        }
        .frame(height: 180)
    }

    private func barOpacity(_ bucket: SpendBucket, selected: SpendBucket?) -> Double {
        if let selected { return bucket.id == selected.id ? 1 : 0.35 }
        return bucket.isPartial ? 0.4 : 1
    }

    // MARK: By provider

    private struct ProviderRow: Identifiable {
        let provider: Provider
        let cost: Double
        let tokens: Int?

        var id: Provider { provider }
    }

    private func providerRows(points: [DailyTokenPoint], buckets: [SpendBucket]) -> [ProviderRow] {
        #if os(macOS)
        if period.isThisMacOnly {
            // Only Claude's logs are kept past 30 days. Count the days the
            // chart shows, so the row agrees with its bars.
            guard let first = buckets.first?.start else { return [] }
            let shown = points.filter { $0.date >= first }
            guard shown.contains(where: { $0.costUSD > 0 || $0.tokens > 0 }) else { return [] }
            return [ProviderRow(
                provider: .claude,
                cost: shown.reduce(0) { $0 + $1.costUSD },
                tokens: shown.reduce(0) { $0 + $1.tokens }
            )]
        }
        #endif
        return viewModel.spendProviders
            .compactMap { provider in
                viewModel.spendCost(for: provider, period: period).map {
                    ProviderRow(
                        provider: provider,
                        cost: $0,
                        tokens: viewModel.spendTokens(for: provider, period: period)
                    )
                }
            }
            .sorted { $0.cost > $1.cost }
    }

    private func providerRow(_ row: ProviderRow) -> some View {
        HStack(spacing: 8) {
            ProviderIcon(row.provider, size: 20)
            Text(row.provider.displayName)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.cost, format: Self.usd)
                    .monospacedDigit()
                // Grok Build logs no billable tokens, so its cost is estimated.
                if row.provider == .grok {
                    Text("Estimated")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let tokens = row.tokens {
                    Text("\(tokens, format: .number.notation(.compactName)) tokens")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var byProviderFooter: String {
        #if os(macOS)
        if period.isThisMacOnly {
            return "Only Claude's logs are kept beyond 30 days, so \(period.spendTitle) shows Claude on this Mac."
        }
        let logs = viewModel.showsUsageSourcePicker ? "each Mac's" : "this Mac's"
        #else
        let logs = viewModel.showsUsageSourcePicker ? "each Mac's" : "your Mac's"
        #endif
        return "Cost is read from \(logs) local logs."
    }

    #if os(macOS)
    private func tokenErrorSection(_ error: TokenUsageError) -> some View {
        Section {
            HStack(alignment: .top) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Unable to load token data")
                        Text(error.errorDescription ?? "Unknown error")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                Spacer()
                Button("Retry") {
                    Task { await viewModel.refresh(force: true) }
                }
                .disabled(viewModel.isLoadingTokenUsage)
            }
        }
    }
    #endif

    // MARK: Mac updates

    /// Names the Macs whose build lacks what `feature` shows, if any. Their
    /// older ledgers still count; the note only says something may be missing.
    private func updateNote(for feature: ContinuityFeature) -> String? {
        #if os(macOS)
        if period.isThisMacOnly { return nil }
        #endif
        let macs = viewModel.macsNeedingUpdate(for: feature)
        guard let mac = macs.first else { return nil }
        let app = Constants.appDisplayName
        let one = macs.count == 1
        switch feature {
        case .spend:
            return one
                ? "May not include all of \(mac.deviceName)'s usage. Update \(app) on it to add the rest."
                : "May not include all usage from \(macs.count) Macs. Update \(app) on them to add the rest."
        case .yearInReview:
            return one
                ? "\(mac.deviceName) may need the latest \(app) to share its year in review."
                : "\(macs.count) Macs may need the latest \(app) to share their year in review."
        case .newerProviders, .bankedResets:
            return nil
        }
    }

    // MARK: Year in review

    @ViewBuilder
    private var wrappedDestination: some View {
        #if os(macOS)
        if let wrapped {
            WrappedView(summary: wrapped)
                .navigationTitle("\(String(wrapped.year)) Wrapped")
        }
        #else
        if let wrapped = viewModel.syncedWrapped {
            WrappedView(summary: wrapped.summary, sourceName: wrapped.deviceName)
                .navigationTitle("\(String(wrapped.summary.year)) Wrapped")
        }
        #endif
    }

    @ViewBuilder
    private var yearInReviewSection: some View {
        #if os(macOS)
        if let wrapped {
            Section {
                NavigationLink(value: Destination.wrapped) {
                    Label {
                        Text("\(String(wrapped.year)) Wrapped")
                        Text("Your coding agent year")
                    } icon: {
                        Image(systemName: "gift")
                    }
                }
            } header: {
                Text("Year in review")
            }
        }
        #else
        let note = updateNote(for: .yearInReview)
        if let wrapped = viewModel.syncedWrapped {
            Section {
                NavigationLink(value: Destination.wrapped) {
                    Label {
                        Text("\(String(wrapped.summary.year)) Wrapped")
                        Text("Your coding agent year, from \(wrapped.deviceName)")
                    } icon: {
                        Image(systemName: "gift")
                    }
                }
            } header: {
                Text("Year in review")
            } footer: {
                Text("Shown once a Mac has shared one.")
            }
        } else if let note {
            // Only when no year is shown: an older Mac's year, if it shared
            // one, still appears above as usual.
            Section {
                Text(note)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Year in review")
            }
        }
        #endif
    }
}

extension View {
    /// Keeps a grouped form to a readable column on a wide iPad, the way
    /// Settings does. No change on the Mac.
    @ViewBuilder
    func readableFormWidth() -> some View {
        #if os(iOS)
        frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
        #else
        self
        #endif
    }
}

#if DEBUG && os(macOS)
@MainActor
private func spendPreviewModel(_ costs: [Provider: Double]) -> UsageViewModel {
    let viewModel = UsageViewModel(credentialProvider: PreviewCredentialProvider())
    seedPreviewSpend(viewModel, costs)
    return viewModel
}

/// Shared with `ScreenshotMode`.
@MainActor
func seedPreviewSpend(_ viewModel: UsageViewModel, _ costs: [Provider: Double]) {
    for (provider, scale) in costs {
        let daily = (0..<30).map { scale * Double(4 + (($0 * 37) % 23)) }
        let tokens = TokenCount(inputTokens: Int(scale * 4_000_000), outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0)
        viewModel.providerDetails[provider] = ProviderDetail(
            today: TokenUsageSummary(tokens: tokens, costUSD: daily.last ?? 0, period: .today),
            yesterday: TokenUsageSummary(tokens: .zero, costUSD: 0, period: .today),
            last30Days: TokenUsageSummary(tokens: tokens, costUSD: daily.reduce(0, +), period: .last30Days),
            byModel: [:],
            dailyCosts: daily
        )
    }
}

#Preview("Spend · providers") {
    NavigationStack { SpendView() }
        .environment(spendPreviewModel([.claude: 1, .codex: 0.25]))
        .frame(width: 760, height: 760)
}

#Preview("Spend · one provider") {
    NavigationStack { SpendView() }
        .environment(spendPreviewModel([.claude: 1]))
        .frame(width: 760, height: 640)
}

#Preview("Spend · empty") {
    NavigationStack { SpendView() }
        .environment(spendPreviewModel([:]))
        .frame(width: 760, height: 560)
}
#endif

#if DEBUG && os(iOS)
/// Two Macs' ledgers, one with a year in review, as iPhone and iPad receive them.
@MainActor
private func spendPreviewModelForPhone(airFeatureLevel: Int = ContinuityFeature.currentLevel) -> UsageViewModel {
    let viewModel = UsageViewModel(defaults: UserDefaults(suiteName: "SpendViewPhonePreview")!)
    viewModel.seedDeviceLedgersForPreview(phonePreviewLedgers(airFeatureLevel: airFeatureLevel))
    return viewModel
}

/// Shared with `ScreenshotMode`.
@MainActor
func phonePreviewLedgers(airFeatureLevel: Int = ContinuityFeature.currentLevel) -> [DeviceUsageLedger] {
    let now = Date()
    func ledger(_ provider: Provider, scale: Double) -> ProviderLedger {
        let daily = (0..<30).map { scale * Double(4 + (($0 * 37) % 23)) }
        let tokens = LedgerTokens(input: Int(scale * 4_000_000))
        return ProviderLedger(
            provider: provider,
            today: LedgerTotals(tokens: tokens, costUSD: daily.last ?? 0),
            yesterday: LedgerTotals(tokens: tokens, costUSD: daily[28]),
            last30Days: LedgerTotals(tokens: tokens, costUSD: daily.reduce(0, +)),
            byModel: [:],
            dailyCosts: daily,
            lastUsedAt: now
        )
    }
    return [
        DeviceUsageLedger(
            deviceID: "studio",
            deviceName: "Studio",
            anchorDay: DeviceUsageLedger.dayKey(for: now),
            publishedAt: now,
            providers: [ledger(.claude, scale: 1), ledger(.codex, scale: 0.25)],
            wrapped: .mock
        ),
        DeviceUsageLedger(
            deviceID: "macbook",
            deviceName: "MacBook Air",
            anchorDay: DeviceUsageLedger.dayKey(for: now),
            publishedAt: now.addingTimeInterval(-3_600),
            providers: [ledger(.claude, scale: 0.3), ledger(.grok, scale: 0.05)],
            featureLevel: airFeatureLevel
        ),
    ]
}

#Preview("Spend · iPhone and iPad") {
    NavigationStack { SpendView() }
        .environment(spendPreviewModelForPhone())
}

#Preview("Spend · a Mac needs an update") {
    NavigationStack { SpendView() }
        .environment(spendPreviewModelForPhone(airFeatureLevel: 0))
}
#endif
