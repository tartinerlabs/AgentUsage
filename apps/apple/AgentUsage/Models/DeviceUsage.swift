//
//  DeviceUsage.swift
//  AgentUsage
//
//  Per-Mac local usage: which Macs to show, and how one Mac's ledger is built
//  from its `ProviderDetail`s and how several ledgers combine back into one.
//

import Foundation
import AgentUsageKit
#if os(macOS)
import SystemConfiguration
#endif

/// Which Macs' local token and cost usage the dashboards show. Quota windows
/// are account-wide and do not depend on this choice.
nonisolated enum UsageSourceSelection: Hashable, Sendable {
    case allMacs
    case mac(id: String)

    private static let macPrefix = "mac:"

    /// Parses the value stored in defaults.
    init?(rawValue: String) {
        if rawValue == "all" {
            self = .allMacs
        } else if rawValue.hasPrefix(Self.macPrefix) {
            let id = String(rawValue.dropFirst(Self.macPrefix.count))
            guard !id.isEmpty else { return nil }
            self = .mac(id: id)
        } else {
            return nil
        }
    }

    /// Stable string form for defaults and picker identity.
    var rawValue: String {
        switch self {
        case .allMacs: "all"
        case .mac(let id): Self.macPrefix + id
        }
    }
}

/// One entry in the usage source picker.
nonisolated struct UsageSourceOption: Identifiable, Hashable, Sendable {
    let selection: UsageSourceSelection
    let title: String
    /// Needs Agent Usage Pro: on iPhone and iPad without it, every Mac but the
    /// main one, and All Macs.
    var isLocked = false
    var id: String { selection.rawValue }
}

/// Mac identity for the ledger this install publishes.
nonisolated enum LocalDeviceIdentity {
    static let deviceIDKey = "continuityDeviceID"

    /// Stable per-install identifier, created on first use.
    static func deviceID(defaults: UserDefaults) -> String {
        if let existing = defaults.string(forKey: deviceIDKey), !existing.isEmpty {
            return existing
        }
        let created = UUID().uuidString
        defaults.set(created, forKey: deviceIDKey)
        return created
    }

    #if os(macOS)
    /// The computer name from System Settings › General › Sharing, read once per
    /// launch. `Host.current()` is avoided because it can block on DNS.
    static let deviceName: String = {
        let name = SCDynamicStoreCopyComputerName(nil, nil)
            .map { $0 as String }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let name, !name.isEmpty else { return "Mac" }
        return name
    }()
    #endif
}

nonisolated enum DeviceUsageMerge {
    /// The Mac shown on iPhone and iPad without Agent Usage Pro: the one with
    /// the most token cost over the last 30 days, then the most input and
    /// output tokens, so the Mac used for daily work is the one shown. Days a
    /// Mac published before that window don't count, the same as in Spend, so
    /// a retired Mac's last total can't keep it the main Mac. Ties fall to the
    /// device ID so the choice holds between refreshes.
    static func mainDeviceID(
        from ledgers: [DeviceUsageLedger],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String? {
        func usage(_ ledger: DeviceUsageLedger) -> (cost: Double, tokens: Int) {
            guard let rawOffset = DeviceUsageLedger.dayOffset(from: ledger.anchorDay, to: now, calendar: calendar),
                  max(rawOffset, 0) < dailyCostDays
            else { return (0, 0) }
            let daysInWindow = dailyCostDays - max(rawOffset, 0)
            return ledger.providers.filter(\.hasTokenUsage).reduce((cost: 0, tokens: 0)) { total, provider in
                let month = provider.last30Days
                let cost = provider.dailyCosts.isEmpty
                    ? month.costUSD
                    : provider.dailyCosts.suffix(daysInWindow).reduce(0, +)
                return (total.cost + cost, total.tokens + month.tokens.input + month.tokens.output)
            }
        }
        return ledgers.max { lhs, rhs in
            let left = usage(lhs), right = usage(rhs)
            if left.cost != right.cost { return left.cost < right.cost }
            if left.tokens != right.tokens { return left.tokens < right.tokens }
            return lhs.deviceID > rhs.deviceID
        }?.deviceID
    }

    /// Days of daily cost carried per provider, matching `ProviderDetail.dailyCosts`.
    static let dailyCostDays = 30

    /// Build this Mac's ledger from its local provider details. Details with
    /// neither token usage nor effort sessions have nothing to share.
    static func ledger(
        deviceID: String,
        deviceName: String,
        details: [Provider: ProviderDetail],
        wrapped: WrappedSummary? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DeviceUsageLedger {
        let providers = details
            .filter { $0.value.hasTokenUsage || !$0.value.effortSummaries.isEmpty }
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .map { provider, detail in
                ProviderLedger(
                    provider: provider,
                    hasTokenUsage: detail.hasTokenUsage,
                    today: LedgerTotals(detail.today),
                    yesterday: LedgerTotals(detail.yesterday),
                    last30Days: LedgerTotals(detail.last30Days),
                    byModel: detail.byModel.mapValues { LedgerTokens($0) },
                    dailyCosts: detail.dailyCosts,
                    effortSummaries: detail.effortSummaries,
                    lastUsedAt: detail.lastUsedAt
                )
            }
        return DeviceUsageLedger(
            deviceID: deviceID,
            deviceName: deviceName,
            anchorDay: DeviceUsageLedger.dayKey(for: now, calendar: calendar),
            publishedAt: now,
            providers: providers,
            wrapped: wrapped
        )
    }

    /// The year in review to show from `ledgers`: the latest year, and within it
    /// the Mac with the most tokens. Nil when no Mac shared one.
    static func wrapped(from ledgers: [DeviceUsageLedger]) -> (summary: WrappedSummary, deviceName: String)? {
        ledgers
            .compactMap { ledger in ledger.wrapped.map { (summary: $0, deviceName: ledger.deviceName) } }
            .max { ($0.summary.year, $0.summary.totalTokens) < ($1.summary.year, $1.summary.totalTokens) }
    }

    /// Combine one provider's usage across `ledgers` as of `now`.
    ///
    /// A ledger published on an earlier day is shifted: its "today" becomes
    /// "yesterday" a day later, and its daily costs move left. Its 30-day total
    /// and model split are kept until the ledger is 30 days old, so they can
    /// slightly overcount the oldest day. Effort periods follow the same rule
    /// against their own length, so a stale ledger drops out of "Today" first
    /// and out of "Year" last. Sessions live on one Mac, so counts add up.
    /// Nil when no ledger has usage for the provider.
    static func detail(
        for provider: Provider,
        from ledgers: [DeviceUsageLedger],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ProviderDetail? {
        var today = LedgerTotals.zero
        var yesterday = LedgerTotals.zero
        var last30Days = LedgerTotals.zero
        var byModel: [String: LedgerTokens] = [:]
        var dailyCosts = Array(repeating: 0.0, count: dailyCostDays)
        var effort: [EffortPeriodSummary] = []
        var lastUsedAt: Date?
        var hasTokenUsage = false

        for ledger in ledgers {
            guard let entry = ledger.provider(provider),
                  let rawOffset = DeviceUsageLedger.dayOffset(
                      from: ledger.anchorDay,
                      to: now,
                      calendar: calendar
                  )
            else { continue }
            // A Mac in a time zone ahead of this device can publish "tomorrow".
            let offset = max(rawOffset, 0)

            effort.append(contentsOf: entry.effortSummaries.filter { offset < days(in: $0.period) })

            guard entry.hasTokenUsage, offset < dailyCostDays else { continue }
            hasTokenUsage = true

            if offset == 0 {
                today = today + entry.today
                yesterday = yesterday + entry.yesterday
            } else if offset == 1 {
                yesterday = yesterday + entry.today
            }
            last30Days = last30Days + entry.last30Days
            for (model, tokens) in entry.byModel {
                byModel[model] = (byModel[model] ?? .zero) + tokens
            }

            let count = entry.dailyCosts.count
            for (index, cost) in entry.dailyCosts.enumerated() {
                let daysAgo = (count - 1 - index) + offset
                let target = dailyCostDays - 1 - daysAgo
                if dailyCosts.indices.contains(target) {
                    dailyCosts[target] += cost
                }
            }

            if let used = entry.lastUsedAt {
                lastUsedAt = lastUsedAt.map { max($0, used) } ?? used
            }
        }

        let effortSummaries = combinedEffort(effort)
        guard hasTokenUsage || !effortSummaries.isEmpty else { return nil }
        return ProviderDetail(
            today: today.summary(period: .today),
            yesterday: yesterday.summary(period: .today),
            last30Days: last30Days.summary(period: .last30Days),
            byModel: byModel.mapValues { TokenCount($0) },
            dailyCosts: hasTokenUsage ? dailyCosts : [],
            effortSummaries: effortSummaries,
            hasTokenUsage: hasTokenUsage,
            lastUsedAt: lastUsedAt
        )
    }

    /// Sum session counts per period and level. Output follows
    /// `EffortPeriod.allCases`, with levels in presentation order.
    static func combinedEffort(_ summaries: [EffortPeriodSummary]) -> [EffortPeriodSummary] {
        EffortPeriod.allCases.compactMap { period in
            let matching = summaries.filter { $0.period == period }
            guard !matching.isEmpty else { return nil }
            var counts: [EffortLevel: Int] = [:]
            for summary in matching {
                for level in summary.levels {
                    counts[level.level, default: 0] += level.sessionCount
                }
            }
            return EffortPeriodSummary(
                period: period,
                levels: counts
                    .map { EffortLevelCount(level: $0.key, sessionCount: $0.value) }
                    .sorted { $0.level < $1.level },
                classifiedSessionCount: matching.reduce(0) { $0 + $1.classifiedSessionCount },
                unclassifiedSessionCount: matching.reduce(0) { $0 + $1.unclassifiedSessionCount }
            )
        }
    }

    /// Calendar days an effort period spans, counting today as one.
    static func days(in period: EffortPeriod) -> Int {
        switch period {
        case .today: 1
        case .last7Days: 7
        case .last30Days: 30
        case .last90Days: 90
        case .last180Days: 180
        case .lastYear: 365
        }
    }
}

extension LedgerTokens {
    nonisolated init(_ tokens: TokenCount) {
        self.init(
            input: tokens.inputTokens,
            output: tokens.outputTokens,
            cacheCreation: tokens.cacheCreationTokens,
            cacheRead: tokens.cacheReadTokens,
            reasoning: tokens.reasoningTokens,
            cacheCreation1h: tokens.cacheCreation1hTokens
        )
    }
}

extension LedgerTotals {
    nonisolated init(_ summary: TokenUsageSummary) {
        self.init(tokens: LedgerTokens(summary.tokens), costUSD: summary.costUSD)
    }

    nonisolated func summary(period: UsagePeriod) -> TokenUsageSummary {
        TokenUsageSummary(tokens: TokenCount(tokens), costUSD: costUSD, period: period)
    }
}

extension TokenCount {
    nonisolated init(_ tokens: LedgerTokens) {
        self.init(
            inputTokens: tokens.input,
            outputTokens: tokens.output,
            cacheCreationTokens: tokens.cacheCreation,
            cacheReadTokens: tokens.cacheRead,
            reasoningTokens: tokens.reasoning,
            cacheCreation1hTokens: tokens.cacheCreation1h
        )
    }
}
