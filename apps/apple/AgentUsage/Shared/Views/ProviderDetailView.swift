//
//  ProviderDetailView.swift
//  AgentUsage
//
//  One provider's detail as a grouped form: why the numbers are not live (only
//  when they aren't), limits, spend, breakdowns, effort, then plan and links.
//  The Mac and iPad sidebar destination, and the pushed detail on iPhone.
//

import AgentUsageKit
import Charts
import SwiftUI

struct ProviderDetailView: View {
    let provider: Provider

    @Environment(UsageViewModel.self) private var viewModel
    #if os(iOS)
    @Environment(ProStore.self) private var proStore
    @Environment(\.presentProPaywall) private var presentProPaywall
    #endif

    private static let usd = FloatingPointFormatStyle<Double>.Currency(code: "USD").presentation(.narrow)

    var body: some View {
        // Reset times and countdowns are minute-granularity.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            form(now: context.date)
        }
        .navigationTitle(provider.displayName)
        #if os(iOS)
        .refreshable { await viewModel.refreshOnRequest() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // The subtitles carry pace words, which change by the minute.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    LiveActivityPinMenu(
                        manager: viewModel.liveActivityManager,
                        snapshots: usage.map { [$0] } ?? [],
                        now: context.date,
                        isProUnlocked: proStore.isUnlocked,
                        onUnlock: { presentProPaywall(.pinMenu) },
                        listsWindowsDirectly: true
                    )
                }
            }
        }
        #endif
    }

    /// Said wherever a provider's limits appear without token usage, so a
    /// missing Spend section reads as a fact about the provider, not an error.
    static func quotaOnlyNote(for provider: Provider) -> String {
        "\(provider.displayName) reports quota only. Token usage and cost aren't tracked."
    }

    private var usage: ProviderUsageSnapshot? {
        viewModel.usageSnapshot(for: provider)
    }

    private func form(now: Date) -> some View {
        let detail = viewModel.providerDetail(for: provider)
        return Form {
            statusSection(now: now)
            limitsSection(now: now)
            #if os(macOS)
            if provider == .claude {
                ClaudeResetsSection(now: now)
            }
            #endif
            if !provider.supports(.tokenCost) {
                Section {
                    Text(Self.quotaOnlyNote(for: provider))
                        .foregroundStyle(.secondary)
                }
            }
            if let detail, provider.supports(.tokenCost), detail.hasTokenUsage {
                spendSection(detail, now: now)
            }
            breakdownSection(detail)
            if !viewModel.effortSummaries(for: provider).isEmpty {
                ProviderEffortSection(provider: provider)
            }
            aboutSection(now: now)
        }
        .formStyle(.grouped)
        .readableFormWidth()
    }

    // MARK: - Status

    /// Only when the numbers are not live. Neutral symbol and words, never a
    /// pace colour: its place at the top gives it weight.
    @ViewBuilder
    private func statusSection(now: Date) -> some View {
        let status = viewModel.status(for: provider, now: now)
        if status != .fresh {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(statusTitle(status, now: now))
                            .font(.headline)
                        Text(status.detail(fetchedAt: usage?.fetchedAt, now: now))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } icon: {
                    Image(systemName: status.freshnessSymbol)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                if let url = provider.links.first(where: { $0.label == "Status" })?.url {
                    Link("Open \(provider.displayName) Status", destination: url)
                }
            }
        }
    }

    private func statusTitle(_ status: ProviderStatus, now: Date) -> String {
        guard let fetchedAt = usage?.fetchedAt else { return status.title }
        return "\(status.title), updated \(DateFormatters.relativeDescription(from: fetchedAt, to: now))"
    }

    // MARK: - Limits

    @ViewBuilder
    private func limitsSection(now: Date) -> some View {
        if let usage {
            let showExtra = viewModel.showExtraUsageIndicators
            let credits = Self.resetCredits(in: usage, now: now)
            Section {
                ForEach(usage.windows) { window in
                    UsageRowView(
                        title: window.limitName,
                        usage: window,
                        now: now,
                        showExtraUsage: showExtra,
                        isCurrent: viewModel.status(for: provider, now: now) == .fresh
                    )
                }
                if showExtra, let extraUsage = usage.extraUsage {
                    ExtraUsageRow(extraUsage: extraUsage, capResetsAt: usage.extraUsageCapResetsAt)
                }
                if let credits {
                    ProviderValueRow(
                        name: "Limit resets",
                        value: "\(credits.availableCount) available",
                        note: resetCreditsNote(credits, now: now),
                        detail: Self.resetPaceNote(credits, for: provider, in: viewModel, now: now)
                    )
                    .help(credits.tooltipText(now: now) ?? "")
                }
                if let balance = usage.creditBalance?.displayValue {
                    ProviderValueRow(name: "Credits", value: balance)
                }
                if usage.windows.isEmpty, !(showExtra && usage.extraUsage != nil),
                   credits == nil, usage.creditBalance?.displayValue == nil {
                    Text("No live limits reported.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Limits")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if !usage.windows.isEmpty {
                        Text("The bar shows usage. The marker shows how much time has elapsed.")
                    }
                    #if os(iOS)
                    if provider == .claude, let note = Self.bankedResetsUpdateNote(in: viewModel) {
                        Text(note)
                    }
                    #endif
                }
            }
        }
    }

    /// Banked resets to list under Limits. On the Mac, Claude's have a section of their own.
    static func resetCredits(in usage: ProviderUsageSnapshot, now: Date) -> RateLimitResetCredits? {
        guard usage.provider == .claude else { return usage.rateLimitResetCredits }
        #if os(macOS)
        return nil
        #else
        // The Mac that shared them may have been off since one expired or was used. Ones added by
        // hand there count until they expire or are removed.
        guard let shared = usage.rateLimitResetCredits,
              shared.enteredAt != nil || shared.isRecentReport(at: now)
        else { return nil }
        return shared.removingExpired(at: now)
        #endif
    }

    #if os(iOS)
    /// Said while every Mac sharing usage may be too old to share banked resets in full. iPhone
    /// can't tell whether there are any; one up-to-date Mac silences it.
    static func bankedResetsUpdateNote(in viewModel: UsageViewModel) -> String? {
        let ledgers = viewModel.deviceLedgers
        guard ledgers.contains(where: { viewModel.featuresNeedingUpdate(on: $0).contains(.bankedResets) }),
              !ledgers.contains(where: { $0.supports(.bankedResets) })
        else { return nil }
        return "Banked limit resets may be missing or incomplete. Update \(Constants.appDisplayName) on your Mac to see them in full."
    }
    #endif

    /// Said about the expiry that `resetCreditsNote` names, so nil when a Claude reset that does
    /// not refill the weekly limit expires sooner.
    static func resetPaceNote(
        _ credits: RateLimitResetCredits,
        for provider: Provider,
        in viewModel: UsageViewModel,
        now: Date
    ) -> String? {
        guard provider == .codex || credits.weeklyExpirations.first == credits.soonestExpiration else { return nil }
        return viewModel.resetPaceNote(for: credits, provider: provider, now: now)
    }

    /// "1 expires in 5h" within a day, "1 expires Fri 9 AM" within the week,
    /// otherwise "1 expires 22 Oct". Words, not orange.
    private func resetCreditsNote(_ credits: RateLimitResetCredits, now: Date) -> String? {
        guard let soonest = credits.soonestExpiration else { return nil }
        let count = credits.expirations.filter { $0 == soonest }.count
        if credits.hasImminentExpiry(now: now) {
            let remaining = soonest.timeIntervalSince(now)
            guard remaining > 0 else { return "\(count) expires soon" }
            let hours = Int(remaining / 3600)
            let countdown = hours > 0 ? "\(hours)h" : "\(max(1, Int(remaining / 60)))m"
            return "\(count) expires in \(countdown)"
        }
        // Beyond the coming week a bare weekday reads as "this week", so name the date.
        if soonest.timeIntervalSince(now) < 6 * 24 * 3600 {
            return "\(count) expires \(soonest.formatted(.dateTime.weekday(.abbreviated).hour().minute()))"
        }
        return "\(count) expires \(soonest.formatted(.dateTime.day().month(.abbreviated)))"
    }

    // MARK: - Spend

    private func spendSection(_ detail: ProviderDetail, now: Date) -> some View {
        Section {
            LabeledContent("Today", value: detail.today.costUSD, format: Self.usd)
            LabeledContent("Yesterday", value: detail.yesterday.costUSD, format: Self.usd)
            LabeledContent("Last 7 days", value: detail.last7DaysCost, format: Self.usd)
            LabeledContent("Last 30 days", value: detail.last30Days.costUSD, format: Self.usd)
            if detail.dailyCosts.contains(where: { $0 > 0 }) {
                Chart(detail.datedDailyCosts(now: now), id: \.date) { day in
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Cost", day.costUSD))
                }
                .foregroundStyle(AgentUsageColors.usageProgress)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 40)
                .accessibilityLabel("Daily spend, last 30 days")
            }
        } header: {
            Text(isSpendEstimated ? "Spend, estimated" : "Spend")
        } footer: {
            if isSpendEstimated {
                Text("What this would cost on the API, not what you paid. \(provider.displayName) does not log billed tokens. Estimated from how full the context is each turn.")
            } else {
                Text("What this would cost on the API, not what you paid.")
            }
        }
    }

    /// Grok Build logs no billable tokens, so its cost is estimated.
    private var isSpendEstimated: Bool { provider == .grok }

    // MARK: - Breakdown

    @ViewBuilder
    private func breakdownSection(_ detail: ProviderDetail?) -> some View {
        let surfaces = (usage?.usageBreakdown ?? []).filter { $0.percent > 0 }
        let models = (detail?.hasTokenUsage == true) ? detail?.modelShares ?? [] : []
        if !surfaces.isEmpty || !models.isEmpty {
            Section("Breakdown") {
                if !surfaces.isEmpty {
                    DisclosureGroup("Surfaces this week") {
                        ForEach(surfaces) { share in
                            LabeledContent(share.displayName) {
                                Text("\(Int(share.percent.rounded()))%").monospacedDigit()
                            }
                        }
                    }
                }
                if !models.isEmpty {
                    DisclosureGroup("Models, last 30 days") {
                        ForEach(models, id: \.model) { share in
                            LabeledContent {
                                Text(Self.percentText(share.percent)).monospacedDigit()
                            } label: {
                                Text(Self.modelName(share.model))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Wrapped's names for Claude models; other ids stay as logged.
    private static func modelName(_ id: String) -> String {
        id.hasPrefix("claude-") ? WrappedSummary.displayName(forModel: id) : id
    }

    private static func percentText(_ percent: Double) -> String {
        percent < 0.1 ? "<0.1%" : percent.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    // MARK: - Plan, updated and links

    private func aboutSection(now: Date) -> some View {
        Section {
            if let plan = usage?.planName, !plan.isEmpty {
                LabeledContent("Plan", value: plan)
            }
            if let fetchedAt = usage?.fetchedAt {
                LabeledContent("Updated", value: updatedText(fetchedAt, now: now))
            }
            ForEach(provider.links, id: \.label) { link in
                if let url = link.url {
                    Link(destination: url) {
                        Label("\(provider.displayName) \(link.label)", systemImage: "arrow.up.forward.square")
                    }
                }
            }
        }
    }

    private func updatedText(_ fetchedAt: Date, now: Date) -> String {
        let age = DateFormatters.relativeDescription(from: fetchedAt, to: now)
        #if os(iOS)
        return "\(age), from your Mac"
        #else
        return age
        #endif
    }
}

// MARK: - Value row

/// A name and value laid out like a limit row, with an optional neutral note:
/// "Limit resets  2 available / 1 expires Fri 9 AM".
struct ProviderValueRow: View {
    let name: String
    let value: String
    var note: String?
    var noteSymbol = "clock"
    /// A sentence below the note.
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.subheadline)
                Spacer()
                Text(value).font(.headline).monospacedDigit()
            }
            if let note {
                // An HStack, not a Label, so a List row does not indent it.
                HStack(spacing: 4) {
                    Image(systemName: noteSymbol)
                    Text(note)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Effort

/// One effort design on every platform: a period picker (30 days by default),
/// "N sessions · P%" per level, and the coverage sentence as the footer.
struct ProviderEffortSection: View {
    let provider: Provider

    @Environment(UsageViewModel.self) private var viewModel
    @State private var period: EffortPeriod = .last30Days

    var body: some View {
        let summary = viewModel.effortSummary(for: provider, period: period)
        Section {
            Picker("Period", selection: $period) {
                ForEach(EffortPeriod.allCases) { Text($0.displayName).tag($0) }
            }
            #if os(iOS)
            .pickerStyle(.menu)
            #endif
            if let summary, summary.classifiedSessionCount > 0 {
                ForEach(Self.sortedLevels(summary), id: \.level.rawValue) { count in
                    LabeledContent(count.level.displayName) {
                        Text(Self.valueText(count, in: summary)).monospacedDigit()
                    }
                }
            } else if let summary, summary.totalSessionCount > 0 {
                Text("Effort metadata is unavailable for these sessions.")
                    .foregroundStyle(.secondary)
            } else {
                Text("No sessions in this period.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Effort")
        } footer: {
            if let footer = footerText(summary) {
                Text(footer)
            }
        }
    }

    /// Highest effort first; the aggregate "Mixed" last.
    private static func sortedLevels(_ summary: EffortPeriodSummary) -> [EffortLevelCount] {
        summary.levels
            .filter { $0.sessionCount > 0 }
            .sorted {
                let lhsMixed = $0.level == .mixed, rhsMixed = $1.level == .mixed
                if lhsMixed != rhsMixed { return rhsMixed }
                return $1.level < $0.level
            }
    }

    /// "118 sessions · 62%"
    private static func valueText(_ count: EffortLevelCount, in summary: EffortPeriodSummary) -> String {
        let sessions = "\(count.sessionCount) \(count.sessionCount == 1 ? "session" : "sessions")"
        let percent = summary.fraction(for: count.level) * 100
        let percentText = percent > 0 && percent < 1 ? "<1%" : "\(Int(percent.rounded()))%"
        return "\(sessions) · \(percentText)"
    }

    private func footerText(_ summary: EffortPeriodSummary?) -> String? {
        guard let summary, summary.totalSessionCount > 0 else { return nil }
        let classified = summary.classifiedSessionCount
        let total = summary.totalSessionCount
        let noun = total == 1 ? "session" : "sessions"
        let coverage = summary.unclassifiedSessionCount == 0
            ? "All \(total) \(noun) classified."
            : "\(classified) of \(total) \(noun) classified."
        guard viewModel.showsUsageSourcePicker, viewModel.effectiveUsageSource == .allMacs else {
            return coverage
        }
        return "\(coverage) From all Macs."
    }
}

// MARK: - Previews

#if DEBUG
/// A view model loaded from a throwaway defaults suite holding one cached
/// snapshot per provider, so the previews show real rows.
@MainActor
private func providerDetailPreviewModel() -> UsageViewModel {
    let defaults = UserDefaults(suiteName: "ProviderDetailViewPreview")!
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
            rateLimitResetCredits: RateLimitResetCredits(
                availableCount: 2,
                expirations: [now.addingTimeInterval(3 * 86400)],
                checkedAt: now
            ),
            effortSummaries: [
                EffortPeriodSummary(
                    period: .last30Days,
                    levels: [
                        EffortLevelCount(level: .max, sessionCount: 9),
                        EffortLevelCount(level: .xhigh, sessionCount: 41),
                        EffortLevelCount(level: .high, sessionCount: 118),
                        EffortLevelCount(level: .medium, sessionCount: 23),
                    ],
                    classifiedSessionCount: 191,
                    unclassifiedSessionCount: 13
                ),
            ],
            usageBreakdown: [
                UsageShare(key: "claude_code", displayName: "Claude Code", percent: 71),
                UsageShare(key: "chat", displayName: "Claude.ai", percent: 24),
                UsageShare(key: "desktop", displayName: "Claude Desktop", percent: 5),
            ],
            fetchedAt: now.addingTimeInterval(-840)
        ),
        ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                window("codexFiveHour", "5-hour limit", 12, elapsed: 0.4, hours: 5),
                window("codexWeekly", "Weekly limit", 31, elapsed: 0.74, hours: 168),
            ],
            planName: "Pro",
            creditBalance: CreditBalance(remaining: 1250),
            fetchedAt: now
        ),
        ProviderUsageSnapshot(
            provider: .grok,
            windows: [window("grokWeekly", "Weekly limit", 100, elapsed: 0.69, hours: 168)],
            planName: "SuperGrok",
            fetchedAt: now
        ),
        ProviderUsageSnapshot(
            provider: .antigravity,
            windows: [
                window("antigravity.quota.gemini-weekly", "Gemini Models weekly limit", 22, elapsed: 0.35, hours: 168),
                window("antigravity.quota.3p-weekly", "Claude and GPT models weekly limit", 61, elapsed: 0.35, hours: 168),
            ],
            planName: "Pro",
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

#Preview("Provider detail · Claude") {
    NavigationStack { ProviderDetailView(provider: .claude) }
        .environment(providerDetailPreviewModel())
    #if os(macOS)
        .frame(width: 520, height: 820)
    #else
        .environment(ProStore())
    #endif
}

#Preview("Provider detail · Codex") {
    NavigationStack { ProviderDetailView(provider: .codex) }
        .environment(providerDetailPreviewModel())
    #if os(macOS)
        .frame(width: 520, height: 640)
    #else
        .environment(ProStore())
    #endif
}

#Preview("Provider detail · Antigravity") {
    NavigationStack { ProviderDetailView(provider: .antigravity) }
        .environment(providerDetailPreviewModel())
    #if os(macOS)
        .frame(width: 520, height: 560)
    #else
        .environment(ProStore())
    #endif
}

#Preview("Provider detail · Grok") {
    NavigationStack { ProviderDetailView(provider: .grok) }
        .environment(providerDetailPreviewModel())
    #if os(macOS)
        .frame(width: 520, height: 560)
    #else
        .environment(ProStore())
    #endif
}
#endif
