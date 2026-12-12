//
//  TokenRollupTests.swift
//  AgentUsageTests
//

#if os(macOS)
import Foundation
import SwiftData
import Testing
@testable import AgentUsage
@testable import AgentUsageKit

/// The rollups must answer every refresh-time read exactly as a scan of `TokenLogEntry` would,
/// after every kind of write. Each test checks the querier against two references: a plain fold
/// of the raw rows written here, and the querier's own raw path (`useRollups: false`).
@Suite("Token rollups")
struct TokenRollupTests {
    // MARK: - Write paths

    @Test func backfillMatchesRawRows() async throws {
        let fixture = try Fixture(calendar: Self.calendar("Asia/Singapore"))
        try fixture.insertDirectly(Self.generateRows(count: 1_500, seed: 1))
        #expect(try await fixture.importer.ensureRollupsCurrent())
        #expect(try await fixture.importer.ensureRollupsCurrent() == false)
        try await fixture.expectRollupsMatchRawRows()
    }

    @Test func incrementalImportsMatchRawRows() async throws {
        let fixture = try Fixture(calendar: Self.calendar("Asia/Singapore"))
        try await fixture.importer.ensureRollupsCurrent()
        let rows = Self.generateRows(count: 1_200, seed: 2)
        for batch in stride(from: 0, to: rows.count, by: 250) {
            _ = try await fixture.importer.importEntries(rows[batch..<min(batch + 250, rows.count)].map(\.importItem))
        }
        // Re-importing the same lines (an incremental reader re-reading a file) changes nothing.
        _ = try await fixture.importer.importEntries(rows.prefix(300).map(\.importItem))
        try await fixture.expectRollupsMatchRawRows()
    }

    @Test func metadataUpsertsMatchRawRows() async throws {
        let fixture = try Fixture(calendar: Self.calendar("Asia/Singapore"))
        try await fixture.importer.ensureRollupsCurrent()
        let rows = Self.generateRows(count: 800, seed: 3)
        _ = try await fixture.importer.importEntries(rows.map(\.importItem))

        // Move every third row to another session or level, make some subagent rows, and clear
        // some sessions. Moving a session's latest request forces a recompute from raw rows.
        var rewritten = rows
        for index in rewritten.indices where index % 3 == 0 {
            var row = rewritten[index]
            switch index % 4 {
            case 0: row.sessionID = "moved-\(index % 5)"
            case 1: row.effortLevelRaw = row.effortLevelRaw == "high" ? "low" : "high"
            case 2: row.isSubagentSession.toggle()
            default: row.sessionID = ""
            }
            rewritten[index] = row
        }
        let latestPerSession = Dictionary(grouping: rows.filter { !$0.sessionID.isEmpty }, by: \.sessionID)
            .compactMap { $0.value.max { $0.timestamp < $1.timestamp } }
        for latest in latestPerSession {
            if let index = rewritten.firstIndex(where: { $0.messageID == latest.messageID }) {
                rewritten[index].sessionID = "moved-latest"
            }
        }
        _ = try await fixture.importer.importEntries(rewritten.map(\.importItem))
        try await fixture.expectRollupsMatchRawRows()
    }

    @Test func zeroCostRecalculationMatchesRawRows() async throws {
        let fixture = try Fixture(calendar: Self.calendar("Asia/Singapore"))
        var rows = Self.generateRows(count: 600, seed: 4)
        for index in rows.indices where index % 2 == 0 {
            rows[index].storedCost = 0
        }
        try fixture.insertDirectly(rows)
        try await fixture.importer.ensureRollupsCurrent()

        #expect(try await fixture.importer.recalculateZeroCostEntries() > 0)
        try await fixture.expectRollupsMatchRawRows()
    }

    @Test func fullRecalculationMatchesRawRows() async throws {
        let fixture = try Fixture(calendar: Self.calendar("Asia/Singapore"))
        var rows = Self.generateRows(count: 6_000, seed: 5)
        for index in rows.indices where index % 3 != 0 {
            rows[index].storedCost = 99.5
        }
        try fixture.insertDirectly(rows)
        try await fixture.importer.ensureRollupsCurrent()

        #expect(try await fixture.importer.recalculateAllCosts() > 0)
        try await fixture.expectRollupsMatchRawRows()
        try await fixture.expectStoredCostsArePriced()
    }

    @Test func cleanupMatchesRawRows() async throws {
        let fixture = try Fixture(calendar: Self.calendar("Asia/Singapore"))
        // Rows from 16 months ago to now; sessions straddle the 13-month cutoff, and some
        // sessions' latest request is deleted.
        let rows = Self.generateRows(count: 1_500, seed: 6, daysBack: 480, sessionCount: 40)
        try fixture.insertDirectly(rows)
        try await fixture.importer.ensureRollupsCurrent()

        try await fixture.importer.cleanupOldEntries()

        let remaining = try fixture.rawRows()
        #expect(remaining.count < rows.count)
        let cutoff = fixture.calendar.startOfDay(
            for: fixture.calendar.date(byAdding: .month, value: -13, to: Date()) ?? Date()
        )
        #expect(remaining.allSatisfy { $0.timestamp >= cutoff })
        let rollupDays = try ModelContext(fixture.container).fetch(FetchDescriptor<TokenDailyRollup>())
        #expect(rollupDays.allSatisfy { $0.dayStart >= cutoff })
        try await fixture.expectRollupsMatchRawRows()
    }

    // MARK: - Time zones

    /// India is UTC+5:30, so local midnight falls in the middle of a UTC hour.
    @Test func halfHourTimeZoneBucketsByLocalDay() async throws {
        let calendar = Self.calendar("Asia/Kolkata")
        let fixture = try Fixture(calendar: calendar)
        var rows = Self.generateRows(count: 900, seed: 7)
        // Rows on both sides of several local midnights, which UTC hours would merge.
        let midnight = calendar.startOfDay(for: Date().addingTimeInterval(-3 * 86_400))
        for (offset, index) in [-61.0, -1, 0, 1, 59, 1_799].enumerated() {
            rows[offset].timestamp = midnight.addingTimeInterval(index)
        }
        try fixture.insertDirectly(rows)
        try await fixture.importer.ensureRollupsCurrent()

        let days = try ModelContext(fixture.container).fetch(FetchDescriptor<TokenDailyRollup>())
        #expect(days.allSatisfy { calendar.startOfDay(for: $0.dayStart) == $0.dayStart })
        try await fixture.expectRollupsMatchRawRows()
    }

    /// A day with a daylight-saving change is 23 or 25 hours long.
    @Test func daylightSavingTimeZoneMatchesRawRows() async throws {
        let fixture = try Fixture(calendar: Self.calendar("America/New_York"))
        try fixture.insertDirectly(Self.generateRows(count: 1_200, seed: 8, daysBack: 400))
        try await fixture.importer.ensureRollupsCurrent()
        try await fixture.expectRollupsMatchRawRows()
    }

    @Test func timeZoneChangeFallsBackToRawRowsUntilRebuilt() async throws {
        let zone = ZoneBox("Asia/Kolkata")
        let fixture = try Fixture(calendar: { zone.calendar })
        try fixture.insertDirectly(Self.generateRows(count: 700, seed: 9))
        try await fixture.importer.ensureRollupsCurrent()

        zone.identifier = "America/Los_Angeles"
        // Rollups are bucketed in Kolkata days: reads must ignore them, and imports must not
        // add Los Angeles days to them.
        _ = try await fixture.importer.importEntries(Self.generateRows(count: 50, seed: 10).map(\.importItem))
        try await fixture.expectRollupsMatchRawRows()
        // That import skipped the rollups, so they must not count as current again when the
        // zone switches back.
        #expect(try TokenRollupStatus.state(in: ModelContext(fixture.container)) == nil)
        zone.identifier = "Asia/Kolkata"
        try await fixture.expectRollupsMatchRawRows()

        zone.identifier = "America/Los_Angeles"
        #expect(try await fixture.importer.ensureRollupsCurrent())
        let rebuilt = try TokenRollupStatus.state(in: ModelContext(fixture.container))
        #expect(rebuilt?.timeZoneIdentifier == "America/Los_Angeles")
        try await fixture.expectRollupsMatchRawRows()
    }

    // MARK: - Migration

    /// A store written with V2 opens through the migration plan, keeps its rows, and backfills.
    @Test func v2StoreMigratesToV3AndBackfills() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TokenRollupTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("default.store")
        let rows = Self.generateRows(count: 300, seed: 11)

        do {
            let schema = Schema(versionedSchema: TokenUsageSchemaV2.self)
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
            )
            let context = ModelContext(container)
            for row in rows {
                context.insert(row.logEntry)
            }
            try context.save()
        }

        let schema = Schema(versionedSchema: TokenUsageSchemaV3.self)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: TokenUsageMigrationPlan.self,
            configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
        )
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<TokenLogEntry>()) == rows.count)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<TokenDailyRollup>()) == 0)

        let fixture = Fixture(container: container, calendar: { .current })
        #expect(try await fixture.importer.ensureRollupsCurrent())
        try await fixture.expectRollupsMatchRawRows()
    }

    // MARK: - Fixture

    private static func calendar(_ identifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: identifier)!
        return calendar
    }

    private final class ZoneBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: String

        init(_ identifier: String) {
            value = identifier
        }

        var identifier: String {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }

        var calendar: Calendar {
            TokenRollupTests.calendar(identifier)
        }
    }

    /// A row as the tests write it; `storedCost` set means "insert with this cost".
    struct Row {
        var messageID: String
        var timestamp: Date
        var model: String
        var tokens: TokenCount
        var fastMode: Bool
        var sessionID: String
        var effortLevelRaw: String?
        var isSubagentSession: Bool
        var storedCost: Double?

        var usageEntry: UsageEntry {
            UsageEntry(
                model: model,
                tokens: tokens,
                timestamp: timestamp,
                sessionID: sessionID,
                effortLevel: effortLevelRaw.map(EffortLevel.init(rawValue:)),
                isSubagentSession: isSubagentSession,
                fastMode: fastMode
            )
        }

        var importItem: (entry: UsageEntry, messageId: String, requestId: String) {
            (usageEntry, messageID, "req")
        }

        var logEntry: TokenLogEntry {
            let cost = storedCost ?? ModelPricing.costUSD(
                provider: "anthropic",
                model: model,
                inputTokens: tokens.inputTokens,
                outputTokens: tokens.outputTokens,
                cacheReadTokens: tokens.cacheReadTokens,
                cacheWriteTokens: tokens.cacheCreationTokens,
                reasoningTokens: 0,
                cacheWrite1hTokens: tokens.cacheCreation1hTokens,
                fastMode: fastMode
            ) ?? 0
            return TokenLogEntry(
                messageId: messageID,
                requestId: "req",
                modelName: model,
                inputTokens: tokens.inputTokens,
                outputTokens: tokens.outputTokens,
                cacheCreationTokens: tokens.cacheCreationTokens,
                cacheReadTokens: tokens.cacheReadTokens,
                timestamp: timestamp,
                costUSD: cost,
                sessionID: sessionID,
                effortLevelRaw: effortLevelRaw,
                isSubagentSession: isSubagentSession,
                cacheCreation1hTokens: tokens.cacheCreation1hTokens,
                isFastMode: fastMode
            )
        }
    }

    /// Deterministic rows spread over `daysBack` days up to now, with zero-token rows, fast-mode
    /// rows, blank sessions, subagent sessions, rows without a level and a whole-second
    /// timestamp shared by several rows.
    static func generateRows(count: Int, seed: UInt64, daysBack: Double = 60, sessionCount: Int = 25) -> [Row] {
        var random = SplitMix64(seed: seed)
        let models = ["claude-opus-4-5-20251101", "claude-sonnet-4-5", "claude-haiku-4-5", "claude-fable-5"]
        let levels: [String?] = [nil, "low", "medium", "high", "xhigh"]
        let now = Date()
        return (0..<count).map { index in
            let age = random.unit() * daysBack * 86_400
            let timestamp = index % 97 == 0
                ? Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate - 86_400).rounded())
                : now.addingTimeInterval(-max(age, 1))
            let zeroTokens = index % 41 == 0
            let cacheCreation = zeroTokens ? 0 : random.int(5_000)
            let tokens = TokenCount(
                inputTokens: zeroTokens ? 0 : random.int(4_000),
                outputTokens: zeroTokens ? 0 : random.int(2_000),
                cacheCreationTokens: cacheCreation,
                cacheReadTokens: zeroTokens ? 0 : random.int(80_000),
                cacheCreation1hTokens: cacheCreation / 3
            )
            let sessionRoll = random.int(100)
            let sessionID = sessionRoll < 6 ? "" : sessionRoll < 9 ? "   " : "session-\(random.int(sessionCount))"
            return Row(
                messageID: "msg-\(seed)-\(index)",
                timestamp: timestamp,
                model: models[random.int(models.count)],
                tokens: tokens,
                fastMode: random.int(10) == 0,
                sessionID: sessionID,
                effortLevelRaw: levels[random.int(levels.count)],
                isSubagentSession: random.int(7) == 0,
                storedCost: nil
            )
        }
    }

    struct SplitMix64 {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func unit() -> Double {
            Double(next() >> 11) / Double(1 << 53)
        }

        mutating func int(_ upperBound: Int) -> Int {
            Int(next() % UInt64(upperBound))
        }
    }

    struct Fixture {
        let container: ModelContainer
        let calendarProvider: @Sendable () -> Calendar
        let importer: TokenUsageImporter
        let querier: TokenUsageQuerier

        var calendar: Calendar { calendarProvider() }

        init(calendar: Calendar) throws {
            let schema = Schema(versionedSchema: TokenUsageSchemaV3.self)
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
            )
            self.init(container: container, calendar: { calendar })
        }

        init(calendar: @escaping @Sendable () -> Calendar) throws {
            let schema = Schema(versionedSchema: TokenUsageSchemaV3.self)
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
            )
            self.init(container: container, calendar: calendar)
        }

        init(container: ModelContainer, calendar: @escaping @Sendable () -> Calendar) {
            self.container = container
            self.calendarProvider = calendar
            self.importer = TokenUsageImporter(modelContainer: container, calendar: calendar)
            self.querier = TokenUsageQuerier(modelContainer: container, calendar: calendar)
        }

        /// Rows written straight to the store, as an older app version would have left them.
        func insertDirectly(_ rows: [Row]) throws {
            let context = ModelContext(container)
            for row in rows {
                context.insert(row.logEntry)
            }
            try context.save()
        }

        struct RawRow {
            let timestamp: Date
            let model: String
            let tokens: TokenCount
            let cost: Double
            let fastMode: Bool
            let sessionID: String?
            let effortLevelRaw: String?
            let isSubagentSession: Bool?
        }

        func rawRows() throws -> [RawRow] {
            try ModelContext(container).fetch(FetchDescriptor<TokenLogEntry>()).map {
                RawRow(
                    timestamp: $0.timestamp,
                    model: $0.modelName,
                    tokens: $0.tokenCount,
                    cost: $0.costUSD,
                    fastMode: $0.isFastMode,
                    sessionID: $0.sessionID,
                    effortLevelRaw: $0.effortLevelRaw,
                    isSubagentSession: $0.isSubagentSession
                )
            }
        }

        func expectStoredCostsArePriced() async throws {
            for row in try ModelContext(container).fetch(FetchDescriptor<TokenLogEntry>()) {
                #expect(row.costUSD != 99.5)
            }
        }

        // MARK: Comparison

        func expectRollupsMatchRawRows(sourceLocation: SourceLocation = #_sourceLocation) async throws {
            let rows = try rawRows()
            let calendar = calendar
            let now = Date()

            // Snapshot: today and the rolling 30 days.
            let snapshot = try await querier.fetchSnapshot()
            let rawSnapshot = try await querier.fetchSnapshot(useRollups: false)
            let windowStart = UsagePeriod.last30Days.startDate
            let todayStart = calendar.startOfDay(for: now)
            let window = rows.filter { $0.timestamp >= windowStart }
            let today = window.filter { $0.timestamp >= todayStart }
            for actual in [snapshot, rawSnapshot] {
                expectTokens(actual.last30Days.tokens, window.reduce(.zero) { $0 + $1.tokens }, sourceLocation)
                expectCost(actual.last30Days.costUSD, window.reduce(0) { $0 + $1.cost }, sourceLocation)
                expectTokens(actual.today.tokens, today.reduce(.zero) { $0 + $1.tokens }, sourceLocation)
                expectCost(actual.today.costUSD, today.reduce(0) { $0 + $1.cost }, sourceLocation)
                #expect(actual.lastUsedAt == window.map(\.timestamp).max(), sourceLocation: sourceLocation)
                let byModel = Dictionary(grouping: window, by: \.model).mapValues { $0.reduce(.zero) { $0 + $1.tokens } }
                #expect(Set(actual.byModel.keys) == Set(byModel.keys), sourceLocation: sourceLocation)
                for (model, tokens) in byModel {
                    expectTokens(actual.byModel[model] ?? .zero, tokens, sourceLocation)
                }
            }

            // Rolling periods with a mid-day start.
            for period in [UsagePeriod.last7Days, .last90Days, .lastYear] {
                let summary = try await querier.fetchSummary(for: period)
                let inPeriod = rows.filter { $0.timestamp >= period.startDate }
                expectTokens(summary.tokens, inPeriod.reduce(.zero) { $0 + $1.tokens }, sourceLocation)
                expectCost(summary.costUSD, inPeriod.reduce(0) { $0 + $1.cost }, sourceLocation)
            }

            // Daily points (menu bar 30 days, Spend 365 days).
            for days in [30, 365] {
                let points = try await querier.fetchDailyTokenPoints(days: days)
                let rawPoints = try await querier.fetchDailyTokenPoints(days: days, useRollups: false)
                #expect(points.map(\.date) == rawPoints.map(\.date), sourceLocation: sourceLocation)
                let first = points.first?.date ?? now
                let byDay = Dictionary(grouping: rows.filter { $0.timestamp >= first }) {
                    calendar.startOfDay(for: $0.timestamp)
                }
                for point in points {
                    let dayRows = byDay[point.date] ?? []
                    #expect(point.tokens == dayRows.reduce(0) { $0 + $1.tokens.totalTokens }, sourceLocation: sourceLocation)
                    expectCost(point.costUSD, dayRows.reduce(0) { $0 + $1.cost }, sourceLocation)
                }
            }

            // Wrapped, for every year with rows: fed row by row, as the old reader did.
            for year in Set(rows.map { calendar.component(.year, from: $0.timestamp) }) {
                var builder = WrappedSummary.Builder(year: year, calendar: calendar)
                for row in rows {
                    let rates = ModelPricing.rates(for: row.model)
                    let savingsPerToken = rates.map { max(0, $0.inputPerMTok - $0.cacheReadPerMTok) / 1_000_000 } ?? 0
                    builder.add(
                        timestamp: row.timestamp,
                        modelName: row.model,
                        totalTokens: row.tokens.totalTokens,
                        cacheReadTokens: row.tokens.cacheReadTokens,
                        costUSD: row.cost,
                        cacheSavingsUSD: Double(row.tokens.cacheReadTokens) * savingsPerToken,
                        isFastMode: row.fastMode
                    )
                }
                let expected = builder.build()
                let actual = try await querier.fetchWrappedSummary(year: year)
                let actualRaw = try await querier.fetchWrappedSummary(year: year, useRollups: false)
                for summary in [actual, actualRaw] {
                    expectWrapped(summary, expected, sourceLocation)
                }
            }

            // Effort sessions over every retained row.
            let samples = rows.compactMap { row -> EffortUsageSample? in
                guard let id = row.sessionID?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
                    return nil
                }
                return EffortUsageSample(
                    provider: .claude,
                    sessionID: id,
                    effortLevel: row.effortLevelRaw.map(EffortLevel.init(rawValue:)),
                    timestamp: row.timestamp,
                    isSubagentSession: row.isSubagentSession ?? false
                )
            }
            let expectedSessions = EffortUsageAggregator.sessionSummaries(from: samples).map(Self.describe)
            let sessions = try await querier.fetchEffortSessionSummaries(since: .distantPast).map(Self.describe)
            let rawSessions = try await querier.fetchEffortSessionSummaries(since: .distantPast, useRollups: false)
                .map(Self.describe)
            #expect(sessions == expectedSessions, sourceLocation: sourceLocation)
            #expect(rawSessions == expectedSessions, sourceLocation: sourceLocation)

            let since = now.addingTimeInterval(-7 * 86_400)
            let expectedRecent = EffortUsageAggregator.sessionSummaries(from: samples)
                .filter { $0.latestTimestamp >= since }
                .map(Self.describe)
            for useRollups in [true, false] {
                let recent = try await querier.fetchEffortSessionSummaries(since: since, useRollups: useRollups)
                    .map(Self.describe)
                #expect(recent == expectedRecent, sourceLocation: sourceLocation)
            }
        }

        private static func describe(_ session: EffortSessionSummary) -> String {
            "\(session.sessionID)|\(session.latestTimestamp.timeIntervalSinceReferenceDate)|\(session.effortLevel?.rawValue ?? "-")"
        }

        private func expectTokens(_ actual: TokenCount, _ expected: TokenCount, _ location: SourceLocation) {
            #expect(actual.inputTokens == expected.inputTokens, sourceLocation: location)
            #expect(actual.outputTokens == expected.outputTokens, sourceLocation: location)
            #expect(actual.cacheCreationTokens == expected.cacheCreationTokens, sourceLocation: location)
            #expect(actual.cacheCreation1hTokens == expected.cacheCreation1hTokens, sourceLocation: location)
            #expect(actual.cacheReadTokens == expected.cacheReadTokens, sourceLocation: location)
        }

        /// Costs are summed in a different order, so they agree to rounding.
        private func expectCost(_ actual: Double, _ expected: Double, _ location: SourceLocation) {
            #expect(abs(actual - expected) <= 1e-9 * max(1, abs(expected)), "\(actual) vs \(expected)", sourceLocation: location)
        }

        private func expectWrapped(_ actual: WrappedSummary?, _ expected: WrappedSummary?, _ location: SourceLocation) {
            guard let actual, let expected else {
                #expect(actual == nil && expected == nil, sourceLocation: location)
                return
            }
            #expect(actual.totalTokens == expected.totalTokens, sourceLocation: location)
            expectCost(actual.totalCostUSD, expected.totalCostUSD, location)
            #expect(actual.activeDays == expected.activeDays, sourceLocation: location)
            #expect(actual.longestStreakDays == expected.longestStreakDays, sourceLocation: location)
            #expect(actual.busiestDay == expected.busiestDay, sourceLocation: location)
            #expect(actual.busiestDayTokens == expected.busiestDayTokens, sourceLocation: location)
            #expect(actual.cacheReadTokens == expected.cacheReadTokens, sourceLocation: location)
            expectCost(actual.cacheSavingsUSD, expected.cacheSavingsUSD, location)
            expectCost(actual.fastModeFraction, expected.fastModeFraction, location)
            #expect(actual.modelShares.map(\.modelName) == expected.modelShares.map(\.modelName), sourceLocation: location)
            #expect(actual.modelShares.map(\.tokens) == expected.modelShares.map(\.tokens), sourceLocation: location)
            #expect(actual.monthlyTokens.map(\.tokens) == expected.monthlyTokens.map(\.tokens), sourceLocation: location)
        }
    }
}
#endif
