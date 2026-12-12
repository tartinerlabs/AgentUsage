//
//  TokenUsageRepository.swift
//  AgentUsage
//

#if os(macOS)
import Foundation
import AgentUsageKit
import SwiftData

/// Visits `TokenLogEntry` rows in `[start, end)`, oldest first, one page at a time.
///
/// A single `fetch` keeps a snapshot of about 3 KB per row alive until the scan ends, and so
/// does `enumerate(_:batchSize:)` (measured on macOS 27.3): about 400 MB for 30 days of heavy
/// use and over 1 GB for the full table. Each page here lives in its own context and is
/// released before the next, so the peak stays near one page. `body` gets that context too, so
/// a caller can change the page's rows and save them.
///
/// Pages are keyed on the indexed `timestamp` rather than an offset, so a concurrent cleanup
/// can't make the scan skip rows. Rows that share a page's last timestamp may continue past
/// the limit, so they are left for the next page, which starts at that timestamp.
nonisolated enum TokenLogPager {
    /// Rows fetched per page.
    static let pageSize = 5_000

    static func forEachPage(
        in container: ModelContainer,
        from start: Date,
        before end: Date = .distantFuture,
        _ body: ([TokenLogEntry], ModelContext) throws -> Void
    ) throws {
        var lowerBound = start
        var includesLowerBound = true
        while true {
            let bound = lowerBound
            let predicate = includesLowerBound
                ? #Predicate<TokenLogEntry> { $0.timestamp >= bound && $0.timestamp < end }
                : #Predicate<TokenLogEntry> { $0.timestamp > bound && $0.timestamp < end }
            var descriptor = FetchDescriptor(predicate: predicate, sortBy: [SortDescriptor(\.timestamp)])
            descriptor.fetchLimit = pageSize
            let context = ModelContext(container)
            let page = try context.fetch(descriptor)
            guard page.count == pageSize, let last = page.last?.timestamp,
                  let lastGroup = page.firstIndex(where: { $0.timestamp == last })
            else {
                try body(page, context)
                return
            }
            if lastGroup > 0 {
                try body(Array(page[..<lastGroup]), context)
                lowerBound = last
                includesLowerBound = true
            } else {
                // The whole page shares one timestamp: read that instant without a limit, then move past it.
                let instantContext = ModelContext(container)
                let instant = FetchDescriptor<TokenLogEntry>(predicate: #Predicate { $0.timestamp == last })
                try body(try instantContext.fetch(instant), instantContext)
                lowerBound = last
                includesLowerBound = false
            }
        }
    }
}

/// One model's usage on one local day: a `TokenDailyRollup` row, or the same totals folded from
/// `TokenLogEntry` rows.
nonisolated struct DailyModelUsage: Sendable {
    let dayStart: Date
    let modelName: String
    var tokens: TokenCount
    var costUSD: Double
    /// Rows with more than zero tokens.
    var requestCount: Int
    /// Rows counted in `requestCount` that were served in fast mode.
    var fastModeRequestCount: Int
    var lastTimestamp: Date
}

nonisolated struct DailyRollupKey: Hashable, Sendable {
    let dayStart: Date
    let modelName: String
}

/// Folds `TokenLogEntry` rows (or cost changes to them) into per day × model totals.
nonisolated struct DailyUsageFold {
    let calendar: Calendar
    private(set) var usage: [DailyRollupKey: DailyModelUsage] = [:]

    init(calendar: Calendar) {
        self.calendar = calendar
    }

    mutating func add(_ entry: TokenLogEntry) {
        let hasTokens = entry.totalTokens > 0
        add(DailyModelUsage(
            dayStart: calendar.startOfDay(for: entry.timestamp),
            modelName: entry.modelName,
            tokens: entry.tokenCount,
            costUSD: entry.costUSD,
            requestCount: hasTokens ? 1 : 0,
            fastModeRequestCount: hasTokens && entry.isFastMode ? 1 : 0,
            lastTimestamp: entry.timestamp
        ))
    }

    /// A re-priced row: only its day × model cost changes.
    mutating func addCost(_ delta: Double, for entry: TokenLogEntry) {
        add(DailyModelUsage(
            dayStart: calendar.startOfDay(for: entry.timestamp),
            modelName: entry.modelName,
            tokens: .zero,
            costUSD: delta,
            requestCount: 0,
            fastModeRequestCount: 0,
            lastTimestamp: entry.timestamp
        ))
    }

    mutating func add(_ other: DailyModelUsage) {
        let key = DailyRollupKey(dayStart: other.dayStart, modelName: other.modelName)
        guard var existing = usage[key] else {
            usage[key] = other
            return
        }
        existing.tokens = existing.tokens + other.tokens
        existing.costUSD += other.costUSD
        existing.requestCount += other.requestCount
        existing.fastModeRequestCount += other.fastModeRequestCount
        existing.lastTimestamp = max(existing.lastTimestamp, other.lastTimestamp)
        usage[key] = existing
    }
}

/// The `EffortSessionRollup` row a `TokenLogEntry` counts towards, or nil for rows that
/// `EffortUsageAggregator` ignores: no session, a blank session, or a subagent session.
nonisolated struct EffortRollupKey: Hashable, Sendable {
    let sessionID: String
    let effortLevelRaw: String?

    init(sessionID: String, effortLevelRaw: String?) {
        self.sessionID = sessionID
        self.effortLevelRaw = effortLevelRaw
    }

    init?(sessionID: String?, effortLevelRaw: String?, isSubagentSession: Bool?) {
        guard isSubagentSession != true,
              let trimmed = sessionID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        self.init(sessionID: trimmed, effortLevelRaw: effortLevelRaw)
    }

    init?(_ entry: TokenLogEntry) {
        self.init(
            sessionID: entry.sessionID,
            effortLevelRaw: entry.effortLevelRaw,
            isSubagentSession: entry.isSubagentSession
        )
    }
}

/// Requests added to and removed from `EffortSessionRollup` rows by one write.
nonisolated struct EffortRollupChanges {
    struct Change {
        var added = 0
        var latestAdded: Date?
        var removed = 0
        var latestRemoved: Date?
    }

    private(set) var changes: [EffortRollupKey: Change] = [:]

    var isEmpty: Bool { changes.isEmpty }

    mutating func add(_ key: EffortRollupKey, at timestamp: Date) {
        var change = changes[key] ?? Change()
        change.added += 1
        change.latestAdded = max(change.latestAdded ?? timestamp, timestamp)
        changes[key] = change
    }

    mutating func remove(_ key: EffortRollupKey, at timestamp: Date) {
        var change = changes[key] ?? Change()
        change.removed += 1
        change.latestRemoved = max(change.latestRemoved ?? timestamp, timestamp)
        changes[key] = change
    }
}

/// Whether the rollup rows can answer reads.
nonisolated enum TokenRollupStatus {
    /// Bump to make every store rebuild its rollups on the next refresh, e.g. after changing
    /// what a rollup row counts.
    static let version = 1

    static func state(in context: ModelContext) throws -> TokenRollupState? {
        var descriptor = FetchDescriptor<TokenRollupState>()
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Built by this version, with days bucketed in `calendar`'s time zone.
    static func isCurrent(in context: ModelContext, calendar: Calendar) throws -> Bool {
        guard let state = try state(in: context) else { return false }
        return state.version == version && state.timeZoneIdentifier == calendar.timeZone.identifier
    }

    /// `date` itself when it is a local midnight, otherwise the next one.
    static func firstMidnight(onOrAfter date: Date, calendar: Calendar) -> Date {
        let dayStart = calendar.startOfDay(for: date)
        guard dayStart < date, let next = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return dayStart
        }
        return calendar.startOfDay(for: next)
    }
}

/// Background actor for querying token usage data (non-blocking aggregations)
///
/// Not a `@ModelActor`; see `TokenUsageImporter`. Reads come from the rollups that the importer
/// maintains, plus raw rows for any part of a window that doesn't cover whole local days. While
/// the rollups aren't current (not built yet, or the time zone changed) every read falls back
/// to paging through `TokenLogEntry` rows.
actor TokenUsageQuerier {
    private let modelContainer: ModelContainer
    private let calendar: @Sendable () -> Calendar

    /// Rows fetched per page when reading raw rows. Internal so tests can straddle page boundaries.
    static let pageSize = TokenLogPager.pageSize

    /// `calendar` is read on every query, so a time zone change takes effect without a relaunch.
    init(modelContainer: ModelContainer, calendar: @escaping @Sendable () -> Calendar = { .current }) {
        self.modelContainer = modelContainer
        self.calendar = calendar
    }

    private func forEachEntry(
        from start: Date,
        before end: Date = .distantFuture,
        _ body: (TokenLogEntry) throws -> Void
    ) throws {
        try TokenLogPager.forEachPage(in: modelContainer, from: start, before: end) { page, _ in
            for entry in page {
                try body(entry)
            }
        }
    }

    /// Per day × model usage of the rows in `[start, end)`.
    ///
    /// Whole local days come from `TokenDailyRollup`; a partial first or last day comes from raw
    /// rows, keyed by the same day, so the totals equal a scan of the window. `useRollups: false`
    /// forces the raw scan (tests compare the two).
    func dailyUsage(
        from start: Date,
        before end: Date = .distantFuture,
        useRollups: Bool = true
    ) throws -> [DailyModelUsage] {
        let calendar = calendar()
        var fold = DailyUsageFold(calendar: calendar)
        guard useRollups, try TokenRollupStatus.isCurrent(in: ModelContext(modelContainer), calendar: calendar) else {
            try forEachEntry(from: start, before: end) { fold.add($0) }
            return Array(fold.usage.values)
        }

        let firstWholeDay = TokenRollupStatus.firstMidnight(onOrAfter: start, calendar: calendar)
        let wholeDaysEnd = end == .distantFuture ? end : calendar.startOfDay(for: end)
        guard firstWholeDay < wholeDaysEnd else {
            // The window lies inside one local day.
            try forEachEntry(from: start, before: end) { fold.add($0) }
            return Array(fold.usage.values)
        }

        if start < firstWholeDay {
            try forEachEntry(from: start, before: firstWholeDay) { fold.add($0) }
        }
        if wholeDaysEnd < end {
            try forEachEntry(from: wholeDaysEnd, before: end) { fold.add($0) }
        }
        let rows = try ModelContext(modelContainer).fetch(FetchDescriptor<TokenDailyRollup>(
            predicate: #Predicate { $0.dayStart >= firstWholeDay && $0.dayStart < wholeDaysEnd }
        ))
        for row in rows {
            fold.add(DailyModelUsage(
                dayStart: row.dayStart,
                modelName: row.modelName,
                tokens: TokenCount(
                    inputTokens: row.inputTokens,
                    outputTokens: row.outputTokens,
                    cacheCreationTokens: row.cacheCreationTokens,
                    cacheReadTokens: row.cacheReadTokens,
                    cacheCreation1hTokens: row.cacheCreation1hTokens
                ),
                costUSD: row.costUSD,
                requestCount: row.requestCount,
                fastModeRequestCount: row.fastModeRequestCount,
                lastTimestamp: row.lastTimestamp
            ))
        }
        return Array(fold.usage.values)
    }

    /// Fetch aggregated summary for a period
    func fetchSummary(for period: UsagePeriod) throws -> TokenUsageSummary {
        let usage = try dailyUsage(from: period.startDate)
        return TokenUsageSummary(
            tokens: usage.reduce(TokenCount.zero) { $0 + $1.tokens },
            costUSD: usage.reduce(0) { $0 + $1.costUSD },
            period: period
        )
    }

    /// Fetch usage breakdown by model for a period
    func fetchByModel(for period: UsagePeriod) throws -> [String: TokenCount] {
        var byModel: [String: TokenCount] = [:]
        for usage in try dailyUsage(from: period.startDate) {
            byModel[usage.modelName] = (byModel[usage.modelName] ?? .zero) + usage.tokens
        }
        return byModel
    }

    /// Fetch per-day token/cost points for the last `days` days (oldest → newest).
    func fetchDailyTokenPoints(days: Int = 30, useRollups: Bool = true) throws -> [DailyTokenPoint] {
        let calendar = calendar()
        let todayStart = calendar.startOfDay(for: Date())
        let startDate = calendar.date(byAdding: .day, value: -(days - 1), to: todayStart) ?? todayStart

        var costByDay: [Date: Double] = [:]
        var tokensByDay: [Date: Int] = [:]
        for usage in try dailyUsage(from: startDate, useRollups: useRollups) {
            costByDay[usage.dayStart, default: 0] += usage.costUSD
            tokensByDay[usage.dayStart, default: 0] += usage.tokens.totalTokens
        }

        return (0..<days).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            return DailyTokenPoint(date: day, costUSD: costByDay[day] ?? 0, tokens: tokensByDay[day] ?? 0)
        }
    }

    /// Fetch normalized Claude effort samples for session-level aggregation, from raw rows.
    func fetchEffortUsageSamples(since startDate: Date) throws -> [EffortUsageSample] {
        var samples: [EffortUsageSample] = []
        try forEachEntry(from: startDate) { entry in
            guard let sessionID = entry.sessionID?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !sessionID.isEmpty
            else {
                return
            }
            samples.append(EffortUsageSample(
                provider: .claude,
                sessionID: sessionID,
                effortLevel: entry.effortLevel,
                timestamp: entry.timestamp,
                isSubagentSession: entry.isSubagentSession ?? false
            ))
        }
        return samples
    }

    /// Claude sessions whose latest request is at or after `startDate`, collapsed as
    /// `EffortUsageAggregator.sessionSummaries` would.
    ///
    /// A session's dominant level counts all its retained requests, including any before
    /// `startDate`, on both the rollup and the raw path. Retention and the effort history are both
    /// 13 months, so that only differs from filtering requests for sessions that straddle the
    /// cleanup cutoff.
    func fetchEffortSessionSummaries(since startDate: Date, useRollups: Bool = true) throws -> [EffortSessionSummary] {
        let context = ModelContext(modelContainer)
        guard useRollups, try TokenRollupStatus.isCurrent(in: context, calendar: calendar()) else {
            return EffortUsageAggregator.sessionSummaries(from: try fetchEffortUsageSamples(since: .distantPast))
                .filter { $0.latestTimestamp >= startDate }
        }

        var sessions: [String: (latest: Date, levelCounts: [EffortLevel: Int])] = [:]
        for row in try context.fetch(FetchDescriptor<EffortSessionRollup>()) {
            var session = sessions[row.sessionID] ?? (row.latestTimestamp, [:])
            session.latest = max(session.latest, row.latestTimestamp)
            if let level = row.effortLevelRaw.map(EffortLevel.init(rawValue:)) {
                session.levelCounts[level, default: 0] += row.requestCount
            }
            sessions[row.sessionID] = session
        }
        return sessions
            .filter { $0.value.latest >= startDate }
            .map { sessionID, session in
                EffortSessionSummary(
                    provider: .claude,
                    sessionID: sessionID,
                    latestTimestamp: session.latest,
                    effortLevel: EffortUsageAggregator.dominantLevel(in: session.levelCounts)
                )
            }
            .sorted { $0.sessionID < $1.sessionID }
    }

    /// Aggregate one calendar year for Wrapped, or `nil` when the year has no usage.
    func fetchWrappedSummary(year: Int, useRollups: Bool = true) throws -> WrappedSummary? {
        try fetchWrappedBuilder(year: year, useRollups: useRollups).build()
    }

    /// This store's Claude usage for one calendar year, folded into a Wrapped builder that
    /// other providers' usage can still be added to.
    func fetchWrappedBuilder(year: Int, useRollups: Bool = true) throws -> WrappedSummary.Builder {
        let calendar = calendar()
        var builder = WrappedSummary.Builder(year: year, calendar: calendar)
        guard let start = calendar.date(from: DateComponents(year: year)),
              let end = calendar.date(from: DateComponents(year: year + 1))
        else {
            return builder
        }
        // What a cached token saved over a fresh input token, per model.
        var savingsPerCacheReadToken: [String: Double] = [:]
        for usage in try dailyUsage(from: start, before: end, useRollups: useRollups) {
            let model = usage.modelName
            let savingsPerToken: Double
            if let cached = savingsPerCacheReadToken[model] {
                savingsPerToken = cached
            } else {
                let rates = ModelPricing.rates(for: model)
                savingsPerToken = rates.map { max(0, $0.inputPerMTok - $0.cacheReadPerMTok) / 1_000_000 } ?? 0
                savingsPerCacheReadToken[model] = savingsPerToken
            }
            builder.add(
                day: usage.dayStart,
                modelName: model,
                totalTokens: usage.tokens.totalTokens,
                cacheReadTokens: usage.tokens.cacheReadTokens,
                costUSD: usage.costUSD,
                cacheSavingsUSD: Double(usage.tokens.cacheReadTokens) * savingsPerToken,
                requestCount: usage.requestCount,
                fastModeRequestCount: usage.fastModeRequestCount
            )
        }
        return builder
    }

    /// Fetch complete snapshot for display.
    ///
    /// Today and the 30-day summary come from one read: today is every day in the 30-day
    /// window from local midnight on.
    func fetchSnapshot(useRollups: Bool = true) throws -> TokenUsageSnapshot {
        let todayStart = calendar().startOfDay(for: Date())
        let usage = try dailyUsage(from: UsagePeriod.last30Days.startDate, useRollups: useRollups)

        var todayTokens = TokenCount.zero
        var todayCost = 0.0
        var totalTokens = TokenCount.zero
        var totalCost = 0.0
        var byModel: [String: TokenCount] = [:]
        var lastUsedAt: Date?
        for day in usage {
            totalTokens = totalTokens + day.tokens
            totalCost += day.costUSD
            byModel[day.modelName] = (byModel[day.modelName] ?? .zero) + day.tokens
            lastUsedAt = lastUsedAt.map { max($0, day.lastTimestamp) } ?? day.lastTimestamp
            if day.dayStart >= todayStart {
                todayTokens = todayTokens + day.tokens
                todayCost += day.costUSD
            }
        }

        return TokenUsageSnapshot(
            today: TokenUsageSummary(tokens: todayTokens, costUSD: todayCost, period: .today),
            last30Days: TokenUsageSummary(
                tokens: totalTokens,
                costUSD: totalCost,
                period: .last30Days
            ),
            byModel: byModel,
            fetchedAt: Date(),
            lastUsedAt: lastUsedAt
        )
    }
}

/// Background actor for importing token usage data, and the only writer of the rollups.
///
/// A plain actor that owns its context, not a `@ModelActor`: `DefaultSerialModelExecutor`
/// runs its jobs on the main thread (measured on macOS 27.3, whichever thread created the
/// actor), so every import and query blocked the UI. A plain actor runs on the shared pool.
///
/// Every write to `TokenLogEntry` updates `TokenDailyRollup` and `EffortSessionRollup` in the
/// same save while the rollups are current. While they aren't, writes skip them, because
/// `ensureRollupsCurrent()` rebuilds them from every row.
actor TokenUsageImporter {
    private let modelContainer: ModelContainer
    private let calendar: @Sendable () -> Calendar
    private lazy var modelContext = ModelContext(modelContainer)

    init(modelContainer: ModelContainer, calendar: @escaping @Sendable () -> Calendar = { .current }) {
        self.modelContainer = modelContainer
        self.calendar = calendar
    }

    // MARK: - Rollups

    /// Rebuilds the rollups when they are missing, from an older version, or bucketed in another
    /// time zone. Returns whether it rebuilt. Call before importing, so that increments never land
    /// on rollups that are about to be replaced.
    @discardableResult
    func ensureRollupsCurrent() throws -> Bool {
        guard try !rollupsAreCurrent() else { return false }
        try rebuildRollups()
        return true
    }

    private func rollupsAreCurrent() throws -> Bool {
        try TokenRollupStatus.isCurrent(in: modelContext, calendar: calendar())
    }

    /// Whether a write should update the rollups. When it shouldn't, because they're stale, the
    /// state row is deleted with the write's save: otherwise switching back to the zone they were
    /// built in would make rollups that miss this write count as current again.
    private func rollupsForWrite() throws -> Bool {
        if try rollupsAreCurrent() { return true }
        try invalidateRollups()
        return false
    }

    /// Marks the rollups stale, so readers ignore them and the next refresh rebuilds them.
    private func invalidateRollups() throws {
        if try TokenRollupStatus.state(in: modelContext) != nil {
            try modelContext.delete(model: TokenRollupState.self)
        }
    }

    /// Runs the part of a write that must land after its first save. If it fails, the rollups
    /// may disagree with the saved rows, so they're marked stale for the next refresh to rebuild.
    private func finishRollupWrite(_ body: () throws -> Void) throws {
        do {
            try body()
        } catch {
            modelContext.rollback()
            try? invalidateRollups()
            try? modelContext.save()
            throw error
        }
    }

    /// Replaces the rollups with totals of every `TokenLogEntry` row, read a page at a time.
    ///
    /// The state row is deleted in the first save and written in the last, so an interrupted
    /// rebuild leaves rollups that readers ignore and the next refresh rebuilds.
    private func rebuildRollups() throws {
        let calendar = calendar()
        try modelContext.delete(model: TokenRollupState.self)
        try modelContext.delete(model: TokenDailyRollup.self)
        try modelContext.delete(model: EffortSessionRollup.self)
        try modelContext.save()

        var daily = DailyUsageFold(calendar: calendar)
        var effort: [EffortRollupKey: (count: Int, latest: Date)] = [:]
        try TokenLogPager.forEachPage(in: modelContainer, from: .distantPast) { page, _ in
            for entry in page {
                daily.add(entry)
                if let key = EffortRollupKey(entry) {
                    let existing = effort[key]
                    effort[key] = (
                        (existing?.count ?? 0) + 1,
                        max(existing?.latest ?? entry.timestamp, entry.timestamp)
                    )
                }
            }
        }

        for usage in daily.usage.values {
            let row = TokenDailyRollup(dayStart: usage.dayStart, modelName: usage.modelName, lastTimestamp: usage.lastTimestamp)
            Self.apply(usage, to: row)
            modelContext.insert(row)
        }
        for (key, value) in effort {
            modelContext.insert(EffortSessionRollup(
                sessionID: key.sessionID,
                effortLevelRaw: key.effortLevelRaw,
                requestCount: value.count,
                latestTimestamp: value.latest
            ))
        }
        modelContext.insert(TokenRollupState(
            version: TokenRollupStatus.version,
            timeZoneIdentifier: calendar.timeZone.identifier,
            builtAt: Date()
        ))
        try modelContext.save()
    }

    private static func apply(_ usage: DailyModelUsage, to row: TokenDailyRollup) {
        row.inputTokens += usage.tokens.inputTokens
        row.outputTokens += usage.tokens.outputTokens
        row.cacheCreationTokens += usage.tokens.cacheCreationTokens
        row.cacheCreation1hTokens += usage.tokens.cacheCreation1hTokens
        row.cacheReadTokens += usage.tokens.cacheReadTokens
        row.costUSD += usage.costUSD
        row.requestCount += usage.requestCount
        row.fastModeRequestCount += usage.fastModeRequestCount
        row.lastTimestamp = max(row.lastTimestamp, usage.lastTimestamp)
    }

    /// Adds per day × model changes to `TokenDailyRollup`, creating rows for new days or models.
    private func applyDaily(_ changes: [DailyRollupKey: DailyModelUsage]) throws {
        let days = changes.keys.map(\.dayStart)
        guard let first = days.min(), let last = days.max() else { return }
        let rows = try modelContext.fetch(FetchDescriptor<TokenDailyRollup>(
            predicate: #Predicate { $0.dayStart >= first && $0.dayStart <= last }
        ))
        var byKey: [DailyRollupKey: TokenDailyRollup] = [:]
        for row in rows {
            byKey[DailyRollupKey(dayStart: row.dayStart, modelName: row.modelName)] = row
        }
        for (key, usage) in changes {
            let row: TokenDailyRollup
            if let existing = byKey[key] {
                row = existing
            } else {
                row = TokenDailyRollup(dayStart: key.dayStart, modelName: key.modelName, lastTimestamp: usage.lastTimestamp)
                modelContext.insert(row)
                byKey[key] = row
            }
            Self.apply(usage, to: row)
        }
    }

    /// Applies request moves to `EffortSessionRollup`. Returns the rows whose latest request may
    /// have been removed: those must be recomputed from raw rows once the change is saved.
    private func applyEffort(_ changes: EffortRollupChanges) throws -> [EffortRollupKey] {
        guard !changes.isEmpty else { return [] }
        let sessionIDs = Array(Set(changes.changes.keys.map(\.sessionID)))
        var byKey: [EffortRollupKey: EffortSessionRollup] = [:]
        for startIndex in stride(from: 0, to: sessionIDs.count, by: 500) {
            let batch = Array(sessionIDs[startIndex..<min(startIndex + 500, sessionIDs.count)])
            for row in try modelContext.fetch(FetchDescriptor<EffortSessionRollup>(
                predicate: #Predicate { batch.contains($0.sessionID) }
            )) {
                byKey[EffortRollupKey(sessionID: row.sessionID, effortLevelRaw: row.effortLevelRaw)] = row
            }
        }

        var needsRecompute: [EffortRollupKey] = []
        for (key, change) in changes.changes {
            let net = change.added - change.removed
            guard let row = byKey[key] else {
                if net > 0, let latest = change.latestAdded {
                    modelContext.insert(EffortSessionRollup(
                        sessionID: key.sessionID,
                        effortLevelRaw: key.effortLevelRaw,
                        requestCount: net,
                        latestTimestamp: latest
                    ))
                }
                if change.removed > 0 {
                    // Removing from a row that wasn't there: let the raw rows decide.
                    needsRecompute.append(key)
                }
                continue
            }
            row.requestCount += net
            if let latest = change.latestAdded {
                row.latestTimestamp = max(row.latestTimestamp, latest)
            }
            if row.requestCount <= 0 {
                modelContext.delete(row)
            } else if let removed = change.latestRemoved, removed >= row.latestTimestamp {
                needsRecompute.append(key)
            }
        }
        return needsRecompute
    }

    /// Rewrites the given effort rows from the saved `TokenLogEntry` rows of their sessions.
    private func recomputeEffort(_ keys: [EffortRollupKey]) throws {
        guard !keys.isEmpty else { return }
        for sessionID in Set(keys.map(\.sessionID)) {
            let levels = Set(keys.filter { $0.sessionID == sessionID }.map(\.effortLevelRaw))
            // Read in a throwaway context: a long session can have thousands of rows. Matches
            // the trimmed ID exactly; Claude session IDs are UUIDs, never padded with whitespace.
            let storedID: String? = sessionID
            var totals: [String?: (count: Int, latest: Date)] = [:]
            for entry in try ModelContext(modelContainer).fetch(FetchDescriptor<TokenLogEntry>(
                predicate: #Predicate { $0.sessionID == storedID }
            )) {
                guard let key = EffortRollupKey(entry), levels.contains(key.effortLevelRaw) else { continue }
                let existing = totals[key.effortLevelRaw]
                totals[key.effortLevelRaw] = (
                    (existing?.count ?? 0) + 1,
                    max(existing?.latest ?? entry.timestamp, entry.timestamp)
                )
            }
            let rows = try modelContext.fetch(FetchDescriptor<EffortSessionRollup>(
                predicate: #Predicate { $0.sessionID == sessionID }
            ))
            for level in levels {
                let row = rows.first { $0.effortLevelRaw == level }
                switch (row, totals[level]) {
                case let (row?, total?):
                    row.requestCount = total.count
                    row.latestTimestamp = total.latest
                case let (row?, nil):
                    modelContext.delete(row)
                case let (nil, total?):
                    modelContext.insert(EffortSessionRollup(
                        sessionID: sessionID,
                        effortLevelRaw: level,
                        requestCount: total.count,
                        latestTimestamp: total.latest
                    ))
                case (nil, nil):
                    break
                }
            }
        }
        try modelContext.save()
    }

    // MARK: - Writes

    /// Import usage entries idempotently and refresh metadata on existing composite IDs.
    func importEntries(_ entries: [(entry: UsageEntry, messageId: String, requestId: String)]) throws -> Int {
        guard !entries.isEmpty else { return 0 }

        let maintainsRollups = try rollupsForWrite()
        var dailyChanges = DailyUsageFold(calendar: calendar())
        var effortChanges = EffortRollupChanges()

        let candidates = entries.map { item in
            (
                entry: item.entry,
                messageId: item.messageId,
                requestId: item.requestId,
                id: "\(item.messageId):\(item.requestId)"
            )
        }
        var existingEntries = try existingEntries(matching: candidates.map(\.id))
        var seenIDs = Set(existingEntries.keys)
        var insertedCount = 0
        var updatedMetadata = false

        for candidate in candidates {
            let entry = candidate.entry
            if let stored = existingEntries[candidate.id] {
                let previousKey = EffortRollupKey(stored)
                if stored.sessionID != entry.sessionID {
                    stored.sessionID = entry.sessionID
                    updatedMetadata = true
                }
                let effortLevelRaw = entry.effortLevel?.rawValue
                if stored.effortLevelRaw != effortLevelRaw {
                    stored.effortLevelRaw = effortLevelRaw
                    updatedMetadata = true
                }
                if stored.isSubagentSession != entry.isSubagentSession {
                    stored.isSubagentSession = entry.isSubagentSession
                    updatedMetadata = true
                }
                let currentKey = EffortRollupKey(stored)
                if maintainsRollups, previousKey != currentKey {
                    if let previousKey {
                        effortChanges.remove(previousKey, at: stored.timestamp)
                    }
                    if let currentKey {
                        effortChanges.add(currentKey, at: stored.timestamp)
                    }
                }
                continue
            }

            guard seenIDs.insert(candidate.id).inserted else { continue }
            let cost = calculateCost(tokens: entry.tokens, model: entry.model, fastMode: entry.fastMode)

            let logEntry = TokenLogEntry(
                messageId: candidate.messageId,
                requestId: candidate.requestId,
                modelName: entry.model,
                inputTokens: entry.tokens.inputTokens,
                outputTokens: entry.tokens.outputTokens,
                cacheCreationTokens: entry.tokens.cacheCreationTokens,
                cacheReadTokens: entry.tokens.cacheReadTokens,
                timestamp: entry.timestamp,
                costUSD: cost,
                sessionID: entry.sessionID,
                effortLevelRaw: entry.effortLevel?.rawValue,
                isSubagentSession: entry.isSubagentSession,
                cacheCreation1hTokens: entry.tokens.cacheCreation1hTokens,
                isFastMode: entry.fastMode
            )

            modelContext.insert(logEntry)
            existingEntries[candidate.id] = logEntry
            insertedCount += 1
            if maintainsRollups {
                dailyChanges.add(logEntry)
                if let key = EffortRollupKey(logEntry) {
                    effortChanges.add(key, at: logEntry.timestamp)
                }
            }
        }

        if insertedCount > 0 || updatedMetadata {
            var needsRecompute: [EffortRollupKey] = []
            if maintainsRollups {
                try applyDaily(dailyChanges.usage)
                needsRecompute = try applyEffort(effortChanges)
            }
            try modelContext.save()
            try finishRollupWrite { try recomputeEffort(needsRecompute) }
        }

        return insertedCount
    }

    private func existingEntries(matching ids: [String]) throws -> [String: TokenLogEntry] {
        let uniqueIDs = Array(Set(ids))
        guard !uniqueIDs.isEmpty else { return [:] }

        var result: [String: TokenLogEntry] = [:]
        for startIndex in stride(from: 0, to: uniqueIDs.count, by: 500) {
            let endIndex = min(startIndex + 500, uniqueIDs.count)
            let batch = Array(uniqueIDs[startIndex..<endIndex])
            let descriptor = FetchDescriptor<TokenLogEntry>(
                predicate: #Predicate { batch.contains($0.id) }
            )
            for entry in try modelContext.fetch(descriptor) {
                result[entry.id] = entry
            }
        }
        return result
    }

    /// Cost for a Claude log entry. Routes through the shared `ModelPricing.costUSD` so the persisted
    /// number matches the in-memory aggregation path (tiered cache + fast-mode aware).
    private func calculateCost(tokens: TokenCount, model: String, fastMode: Bool) -> Double {
        ModelPricing.costUSD(
            provider: "anthropic",
            model: model,
            inputTokens: tokens.inputTokens,
            outputTokens: tokens.outputTokens,
            cacheReadTokens: tokens.cacheReadTokens,
            cacheWriteTokens: tokens.cacheCreationTokens,
            reasoningTokens: tokens.reasoningTokens,
            cacheWrite1hTokens: tokens.cacheCreation1hTokens,
            fastMode: fastMode
        ) ?? 0
    }

    /// Recalculate costs for entries that were imported with $0 cost due to unrecognized models
    func recalculateZeroCostEntries() throws -> Int {
        let descriptor = FetchDescriptor<TokenLogEntry>(
            predicate: #Predicate { $0.costUSD == 0 }
        )

        let maintainsRollups = try rollupsForWrite()
        var dailyChanges = DailyUsageFold(calendar: calendar())
        let entries = try modelContext.fetch(descriptor)
        var updatedCount = 0

        for entry in entries {
            let cost = calculateCost(
                tokens: entry.tokenCount,
                model: entry.modelName,
                fastMode: entry.isFastMode
            )
            if cost > 0 {
                if maintainsRollups {
                    dailyChanges.addCost(cost - entry.costUSD, for: entry)
                }
                entry.costUSD = cost
                updatedCount += 1
            }
        }

        if updatedCount > 0 {
            try applyDaily(dailyChanges.usage)
            try modelContext.save()
        }

        return updatedCount
    }

    /// Re-price every persisted entry with the current cost model. Used once after a cost-model
    /// upgrade. Rows imported before the 1h-cache / fast-mode fields existed re-price with those
    /// defaulting to 0 / standard, so they gain any model-rate corrections but not the new granularity.
    ///
    /// Rows are re-priced a page at a time, each page saved in its own context, so the whole
    /// table is never held at once. Pages commit separately, so the rollups are marked stale
    /// before the first one and rebuilt after the last: an interrupted run leaves them stale for
    /// the next refresh to rebuild, never current with old costs.
    func recalculateAllCosts() throws -> Int {
        try invalidateRollups()
        try modelContext.save()

        var updatedCount = 0
        try TokenLogPager.forEachPage(in: modelContainer, from: .distantPast) { page, context in
            var pageChanged = false
            for entry in page {
                let cost = calculateCost(
                    tokens: entry.tokenCount,
                    model: entry.modelName,
                    fastMode: entry.isFastMode
                )
                if abs(cost - entry.costUSD) > 1e-9 {
                    entry.costUSD = cost
                    updatedCount += 1
                    pageChanged = true
                }
            }
            if pageChanged {
                try context.save()
            }
        }

        // Rows this context had registered may hold old costs; start from the store again.
        modelContext = ModelContext(modelContainer)
        try rebuildRollups()
        return updatedCount
    }

    /// Batch-delete entries (and stale file bookmarks) older than the 13-month retention window,
    /// cut at local midnight so whole rollup days go with them. Runs in-store without
    /// materializing the rows, except to take the deleted requests out of `EffortSessionRollup`
    /// (normally one day's worth).
    func cleanupOldEntries() throws {
        let calendar = calendar()
        let cutoffDate = calendar.startOfDay(
            for: calendar.date(byAdding: .month, value: -13, to: Date()) ?? Date()
        )

        let maintainsRollups = try rollupsForWrite()
        var effortChanges = EffortRollupChanges()
        if maintainsRollups {
            try TokenLogPager.forEachPage(in: modelContainer, from: .distantPast, before: cutoffDate) { page, _ in
                for entry in page {
                    if let key = EffortRollupKey(entry) {
                        effortChanges.remove(key, at: entry.timestamp)
                    }
                }
            }
        }

        try modelContext.delete(
            model: TokenLogEntry.self,
            where: #Predicate { $0.timestamp < cutoffDate }
        )
        // Files untouched for the whole retention window are past the scan cutoff and
        // will never be read again, so their incremental-read bookmarks can go too.
        try modelContext.delete(
            model: ImportedFile.self,
            where: #Predicate { $0.lastModified < cutoffDate }
        )
        // The rollup changes go in the same save as the delete, so the two can't disagree.
        var needsRecompute: [EffortRollupKey] = []
        if maintainsRollups {
            try modelContext.delete(
                model: TokenDailyRollup.self,
                where: #Predicate { $0.dayStart < cutoffDate }
            )
            needsRecompute = try applyEffort(effortChanges)
        }
        try modelContext.save()
        try finishRollupWrite { try recomputeEffort(needsRecompute) }
    }

}

/// Repository for querying token usage data via SwiftData (main actor for UI)
@MainActor
final class TokenUsageRepository {
    private let modelContext: ModelContext
    private let importer: TokenUsageImporter
    private let querier: TokenUsageQuerier

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        self.importer = TokenUsageImporter(modelContainer: modelContext.container)
        self.querier = TokenUsageQuerier(modelContainer: modelContext.container)
    }

    // MARK: - Import Operations

    /// Import usage entries in background and update file state
    func importEntries(
        _ entries: [(entry: UsageEntry, messageId: String, requestId: String)],
        forFile fileURL: URL,
        newByteOffset: Int64,
        newFileSize: Int64,
        newModified: Date
    ) async throws {
        await LiteLLMPricingCache.shared.refreshIfNeeded()
        _ = try await importer.importEntries(entries)

        // Update file state on main actor
        try updateFileState(
            path: fileURL.path,
            byteOffset: newByteOffset,
            fileSize: newFileSize,
            lastModified: newModified
        )
    }

    /// Rebuild the rollups if they aren't current. Call before importing.
    func ensureRollupsCurrent() async throws {
        try await importer.ensureRollupsCurrent()
    }

    /// Recalculate costs for entries that were imported with $0 cost (e.g., new model pricing added)
    func recalculateZeroCostEntries() async throws -> Int {
        await LiteLLMPricingCache.shared.refreshIfNeeded()
        return try await importer.recalculateZeroCostEntries()
    }

    /// Re-price all persisted entries with the current cost model (used once after a cost-model upgrade).
    func recalculateAllCosts() async throws -> Int {
        await LiteLLMPricingCache.shared.refreshIfNeeded()
        return try await importer.recalculateAllCosts()
    }

    // MARK: - File State Operations

    /// Get all file states as a dictionary for incremental reading
    func getAllFileStates() throws -> [String: TokenUsageService.FileState] {
        let descriptor = FetchDescriptor<ImportedFile>()
        let files = try modelContext.fetch(descriptor)

        var states: [String: TokenUsageService.FileState] = [:]
        for file in files {
            states[file.path] = TokenUsageService.FileState(
                byteOffset: file.lastProcessedByteOffset,
                fileSize: file.fileSize,
                lastModified: file.lastModified
            )
        }
        return states
    }

    /// Get or create ImportedFile record for a file
    func getFileState(for path: String) throws -> ImportedFile? {
        let descriptor = FetchDescriptor<ImportedFile>(
            predicate: #Predicate { $0.path == path }
        )
        return try modelContext.fetch(descriptor).first
    }

    /// Update file state after successful import
    func updateFileState(path: String, byteOffset: Int64, fileSize: Int64, lastModified: Date) throws {
        if let existing = try getFileState(for: path) {
            existing.lastProcessedByteOffset = byteOffset
            existing.fileSize = fileSize
            existing.lastModified = lastModified
        } else {
            let newState = ImportedFile(
                path: path,
                lastProcessedByteOffset: byteOffset,
                fileSize: fileSize,
                lastModified: lastModified
            )
            modelContext.insert(newState)
        }

        try modelContext.save()
    }

    /// Reset file state (e.g., when file was truncated)
    func resetFileState(for path: String) throws {
        if let existing = try getFileState(for: path) {
            existing.lastProcessedByteOffset = 0
            existing.fileSize = 0
            try modelContext.save()
        }
    }

    // MARK: - Query Operations (async, runs on background actor)

    /// Fetch aggregated summary for a period (non-blocking)
    func fetchSummary(for period: UsagePeriod) async throws -> TokenUsageSummary {
        try await querier.fetchSummary(for: period)
    }

    /// Fetch usage breakdown by model for a period (non-blocking)
    func fetchByModel(for period: UsagePeriod) async throws -> [String: TokenCount] {
        try await querier.fetchByModel(for: period)
    }

    /// Fetch complete snapshot for display (non-blocking)
    func fetchSnapshot() async throws -> TokenUsageSnapshot {
        try await querier.fetchSnapshot()
    }

    /// Fetch per-day token/cost points (non-blocking)
    func fetchDailyTokenPoints(days: Int = 30) async throws -> [DailyTokenPoint] {
        try await querier.fetchDailyTokenPoints(days: days)
    }

    func fetchEffortUsageSamples(since startDate: Date) async throws -> [EffortUsageSample] {
        try await querier.fetchEffortUsageSamples(since: startDate)
    }

    /// Get total entry count (for debugging/stats)
    func getEntryCount() throws -> Int {
        let descriptor = FetchDescriptor<TokenLogEntry>()
        return try modelContext.fetchCount(descriptor)
    }

    /// Clean up entries older than the retention period (13 months) on the background actor.
    /// 13 months ensures a full calendar year is available for the "Wrapped" feature.
    func cleanupOldEntries() async throws {
        try await importer.cleanupOldEntries()
    }

    /// Reset only incremental cursors in the same context used to read them.
    /// Token rows stay available and the importer updates their metadata in place.
    func resetImportedFileStatesForMetadataBackfill() throws {
        for file in try modelContext.fetch(FetchDescriptor<ImportedFile>()) {
            modelContext.delete(file)
        }
        try modelContext.save()
    }
}
#endif
