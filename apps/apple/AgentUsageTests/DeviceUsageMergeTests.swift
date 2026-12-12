//
//  DeviceUsageMergeTests.swift
//  AgentUsageTests
//

import Testing
import Foundation
@testable import AgentUsage
@testable import AgentUsageKit

@Suite("DeviceUsageMerge")
struct DeviceUsageMergeTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!

    /// A ledger with only Claude's 30-day cost and input tokens set.
    private static func monthLedger(
        _ id: String,
        name: String = "Mac",
        cost: Double,
        inputTokens: Int = 0,
        anchorDay: String = "2026-03-10",
        dailyCosts: [Double] = []
    ) -> DeviceUsageLedger {
        DeviceUsageLedger(
            deviceID: id,
            deviceName: name,
            anchorDay: anchorDay,
            publishedAt: Date(),
            providers: [ProviderLedger(
                provider: .claude,
                today: .zero,
                yesterday: .zero,
                last30Days: LedgerTotals(tokens: LedgerTokens(input: inputTokens), costUSD: cost),
                byModel: [:],
                dailyCosts: dailyCosts,
                lastUsedAt: nil
            )]
        )
    }

    @Test func ledgerLeavesOutDetailsWithoutUsage() {
        let effortOnly = ProviderDetail(
            today: Self.summary(0, period: .today),
            yesterday: Self.summary(0, period: .today),
            last30Days: Self.summary(0, period: .last30Days),
            byModel: [:],
            dailyCosts: [],
            hasTokenUsage: false
        )

        let ledger = DeviceUsageMerge.ledger(
            deviceID: "a",
            deviceName: "Studio",
            details: [.claude: Self.detail(today: 2), .codex: effortOnly],
            now: Self.now,
            calendar: Self.calendar
        )

        #expect(ledger.anchorDay == "2026-03-10")
        #expect(ledger.providers.map(\.provider) == [.claude])
        #expect(ledger.provider(.claude)?.today.tokens.input == 100)
    }

    @Test func sameDayLedgersAreSummed() throws {
        let ledgers = [
            Self.ledger(id: "a", details: [.claude: Self.detail(today: 2, yesterday: 1, month: 10)]),
            Self.ledger(id: "b", details: [.claude: Self.detail(today: 3, yesterday: 4, month: 20)]),
        ]

        let merged = try #require(
            DeviceUsageMerge.detail(for: .claude, from: ledgers, now: Self.now, calendar: Self.calendar)
        )

        #expect(merged.today.costUSD == 5)
        #expect(merged.yesterday.costUSD == 5)
        #expect(merged.last30Days.costUSD == 30)
        #expect(merged.today.tokens.inputTokens == 200)
        #expect(merged.byModel["claude-opus"]?.inputTokens == 200)
        #expect(merged.dailyCosts.count == 30)
        #expect(merged.dailyCosts.last == 5)
        #expect(merged.hasTokenUsage)
    }

    @Test func yesterdaysLedgerShiftsOneDay() throws {
        let yesterday = Self.calendar.date(byAdding: .day, value: -1, to: Self.now)!
        let ledgers = [
            Self.ledger(id: "a", details: [.claude: Self.detail(today: 2, yesterday: 1, month: 10)], at: yesterday),
        ]

        let merged = try #require(
            DeviceUsageMerge.detail(for: .claude, from: ledgers, now: Self.now, calendar: Self.calendar)
        )

        #expect(merged.today.costUSD == 0)
        #expect(merged.yesterday.costUSD == 2)
        #expect(merged.last30Days.costUSD == 10)
        #expect(merged.dailyCosts.last == 0)
        #expect(merged.dailyCosts[28] == 2)
    }

    @Test func ledgersOlderThanThirtyDaysAreIgnored() {
        let old = Self.calendar.date(byAdding: .day, value: -30, to: Self.now)!
        let ledgers = [Self.ledger(id: "a", details: [.claude: Self.detail(today: 2)], at: old)]

        #expect(DeviceUsageMerge.detail(for: .claude, from: ledgers, now: Self.now, calendar: Self.calendar) == nil)
    }

    @Test func missingProviderIsNil() {
        let ledgers = [Self.ledger(id: "a", details: [.claude: Self.detail(today: 2)])]

        #expect(DeviceUsageMerge.detail(for: .codex, from: ledgers, now: Self.now, calendar: Self.calendar) == nil)
    }

    @Test func ledgerKeepsEffortOnlyProviders() throws {
        let effortOnly = ProviderDetail(
            today: Self.summary(0, period: .today),
            yesterday: Self.summary(0, period: .today),
            last30Days: Self.summary(0, period: .last30Days),
            byModel: [:],
            dailyCosts: [],
            effortSummaries: [Self.effort(.last30Days, high: 2)],
            hasTokenUsage: false
        )

        let ledger = Self.ledger(id: "a", details: [.codex: effortOnly])
        let entry = try #require(ledger.provider(.codex))

        #expect(entry.hasTokenUsage == false)
        #expect(entry.effortSummaries == [Self.effort(.last30Days, high: 2)])
    }

    @Test func effortSessionsAddUpAcrossMacs() throws {
        let ledgers = [
            Self.ledger(id: "a", details: [.claude: Self.detail(today: 1, effort: [
                Self.effort(.today, high: 1),
                Self.effort(.last30Days, high: 3, unclassified: 1),
            ])]),
            Self.ledger(id: "b", details: [.claude: Self.detail(today: 1, effort: [
                Self.effort(.last30Days, high: 2, max: 4),
            ])]),
        ]

        let merged = try #require(
            DeviceUsageMerge.detail(for: .claude, from: ledgers, now: Self.now, calendar: Self.calendar)
        )
        let month = try #require(merged.effortSummary(for: .last30Days))

        #expect(merged.effortSummary(for: .today)?.totalSessionCount == 1)
        #expect(month.sessionCount(for: .high) == 5)
        #expect(month.sessionCount(for: .max) == 4)
        #expect(month.levels.map(\.level) == [.high, .max])
        #expect(month.classifiedSessionCount == 9)
        #expect(month.unclassifiedSessionCount == 1)
    }

    @Test func staleLedgerLeavesShortEffortPeriodsFirst() throws {
        let lastWeek = Self.calendar.date(byAdding: .day, value: -8, to: Self.now)!
        let ledgers = [
            Self.ledger(id: "a", details: [.claude: Self.detail(today: 1, effort: [
                Self.effort(.today, high: 1),
                Self.effort(.last7Days, high: 2),
                Self.effort(.last30Days, high: 3),
            ])], at: lastWeek),
        ]

        let merged = try #require(
            DeviceUsageMerge.detail(for: .claude, from: ledgers, now: Self.now, calendar: Self.calendar)
        )

        #expect(merged.effortSummary(for: .today) == nil)
        #expect(merged.effortSummary(for: .last7Days) == nil)
        #expect(merged.effortSummary(for: .last30Days)?.totalSessionCount == 3)
    }

    @Test func effortOutlivesThirtyDayTokenWindow() throws {
        let old = Self.calendar.date(byAdding: .day, value: -40, to: Self.now)!
        let ledgers = [
            Self.ledger(id: "a", details: [.claude: Self.detail(today: 1, effort: [
                Self.effort(.last30Days, high: 3),
                Self.effort(.last90Days, high: 5),
            ])], at: old),
        ]

        let merged = try #require(
            DeviceUsageMerge.detail(for: .claude, from: ledgers, now: Self.now, calendar: Self.calendar)
        )

        #expect(merged.hasTokenUsage == false)
        #expect(merged.dailyCosts.isEmpty)
        #expect(merged.effortSummary(for: .last30Days) == nil)
        #expect(merged.effortSummary(for: .last90Days)?.totalSessionCount == 5)
    }

    @Test func mainMacHasTheMostThirtyDayCost() {
        #expect(DeviceUsageMerge.mainDeviceID(from: []) == nil)
        #expect(DeviceUsageMerge.mainDeviceID(from: [
            Self.monthLedger("laptop", cost: 4, inputTokens: 900),
            Self.monthLedger("work", cost: 20),
        ], now: Self.now, calendar: Self.calendar) == "work")
        // Without cost (e.g. Cursor-only Macs) tokens decide, then the ID, so
        // the main Mac holds between refreshes.
        #expect(DeviceUsageMerge.mainDeviceID(from: [
            Self.monthLedger("b", cost: 0, inputTokens: 10),
            Self.monthLedger("a", cost: 0, inputTokens: 50),
        ], now: Self.now, calendar: Self.calendar) == "a")
        #expect(DeviceUsageMerge.mainDeviceID(from: [
            Self.monthLedger("b", cost: 1),
            Self.monthLedger("a", cost: 1),
        ], now: Self.now, calendar: Self.calendar) == "a")
    }

    @Test func retiredMacStopsBeingTheMainMac() {
        // Studio last published 40 days ago with a big month; the MacBook is in use.
        #expect(DeviceUsageMerge.mainDeviceID(from: [
            Self.monthLedger("studio", cost: 300, anchorDay: "2026-01-29"),
            Self.monthLedger("macbook", cost: 80),
        ], now: Self.now, calendar: Self.calendar) == "macbook")
        // Only days still inside the window count: Studio published 20 days
        // ago, so only its last ten days ($10) count against the MacBook's $80.
        let studio = Self.monthLedger(
            "studio",
            cost: 300,
            anchorDay: "2026-02-18",
            dailyCosts: Array(repeating: 29, count: 10) + Array(repeating: 1, count: 20)
        )
        #expect(DeviceUsageMerge.mainDeviceID(
            from: [studio, Self.monthLedger("macbook", cost: 80)],
            now: Self.now,
            calendar: Self.calendar
        ) == "macbook")
    }

    @Test func usageSourceSelectionRoundTrips() {
        #expect(UsageSourceSelection(rawValue: UsageSourceSelection.allMacs.rawValue) == .allMacs)
        #expect(UsageSourceSelection(rawValue: UsageSourceSelection.mac(id: "x").rawValue) == .mac(id: "x"))
        #expect(UsageSourceSelection(rawValue: "mac:") == nil)
        #expect(UsageSourceSelection(rawValue: "bogus") == nil)
    }

    private static func ledger(
        id: String,
        details: [Provider: ProviderDetail],
        at date: Date? = nil
    ) -> DeviceUsageLedger {
        DeviceUsageMerge.ledger(
            deviceID: id,
            deviceName: id,
            details: details,
            now: date ?? now,
            calendar: calendar
        )
    }

    private static func effort(
        _ period: EffortPeriod,
        high: Int = 0,
        max: Int = 0,
        unclassified: Int = 0
    ) -> EffortPeriodSummary {
        let levels = [
            EffortLevelCount(level: .high, sessionCount: high),
            EffortLevelCount(level: .max, sessionCount: max),
        ].filter { $0.sessionCount > 0 }
        return EffortPeriodSummary(
            period: period,
            levels: levels,
            classifiedSessionCount: high + max,
            unclassifiedSessionCount: unclassified
        )
    }

    private static func detail(
        today: Double,
        yesterday: Double = 0,
        month: Double = 10,
        effort: [EffortPeriodSummary] = []
    ) -> ProviderDetail {
        var dailyCosts = Array(repeating: 0.0, count: 30)
        dailyCosts[28] = yesterday
        dailyCosts[29] = today
        return ProviderDetail(
            today: summary(today, period: .today),
            yesterday: summary(yesterday, period: .today),
            last30Days: summary(month, period: .last30Days),
            byModel: ["claude-opus": tokens],
            dailyCosts: dailyCosts,
            effortSummaries: effort
        )
    }

    private static let tokens = TokenCount(
        inputTokens: 100,
        outputTokens: 10,
        cacheCreationTokens: 0,
        cacheReadTokens: 0
    )

    private static func summary(_ cost: Double, period: UsagePeriod) -> TokenUsageSummary {
        TokenUsageSummary(tokens: tokens, costUSD: cost, period: period)
    }
}

@Suite("Spend series")
struct SpendSeriesTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()

    /// Wednesday 11 March 2026, midday UTC.
    private static let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 12))!

    private static func day(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    }

    private static func detail(dailyCosts: [Double]) -> ProviderDetail {
        let zero = TokenUsageSummary(tokens: .zero, costUSD: 0, period: .today)
        return ProviderDetail(
            today: zero,
            yesterday: zero,
            last30Days: TokenUsageSummary(tokens: .zero, costUSD: 0, period: .last30Days),
            byModel: [:],
            dailyCosts: dailyCosts
        )
    }

    @Test func datedDailyCostsEndToday() {
        let costs = (1...30).map(Double.init)
        let points = Self.detail(dailyCosts: costs).datedDailyCosts(now: Self.now, calendar: Self.calendar)

        #expect(points.count == 30)
        #expect(points.last?.date == Self.day(3, 11))
        #expect(points.last?.costUSD == 30)
        // Index i is today minus (29 - i) days.
        #expect(points[0].date == Self.day(2, 10))
        #expect(points[0].costUSD == 1)
        #expect(points[28].date == Self.day(3, 10))
    }

    @Test func sevenDaySumCountsTheLastSevenDays() {
        let costs = (1...30).map(Double.init)
        #expect(Self.detail(dailyCosts: costs).last7DaysCost == 24 + 25 + 26 + 27 + 28 + 29 + 30)
        #expect(Self.detail(dailyCosts: [2, 3]).last7DaysCost == 5)
        #expect(Self.detail(dailyCosts: []).last7DaysCost == 0)
    }

    @Test func dailyBucketsKeepEveryDay() {
        let points = (0..<3).map { offset in
            DailyTokenPoint(date: Self.day(3, 9 + offset), costUSD: Double(offset + 1), tokens: 0)
        }

        let buckets = SpendBucket.buckets(from: points, unit: .day, calendar: Self.calendar)

        #expect(buckets.map(\.costUSD) == [1, 2, 3])
        #expect(buckets.map(\.isPartial) == [false, false, false])
    }

    @Test func weeklyBucketsDropThePartialFirstWeekAndFlagTheCurrentOne() {
        // Thursday 26 February through Wednesday 11 March: the first week
        // started on Monday 23 February, before the first point.
        let points = (0..<14).map { offset in
            DailyTokenPoint(
                date: Self.calendar.date(byAdding: .day, value: offset, to: Self.day(2, 26))!,
                costUSD: 1,
                tokens: 0
            )
        }

        let buckets = SpendBucket.buckets(from: points, unit: .weekOfYear, calendar: Self.calendar)

        #expect(buckets.map(\.start) == [Self.day(3, 2), Self.day(3, 9)])
        #expect(buckets.map(\.costUSD) == [7, 3])
        #expect(buckets.map(\.isPartial) == [false, true])
    }

    @Test func monthlyBucketsKeepAWholeFirstMonth() {
        let points = [
            DailyTokenPoint(date: Self.day(1, 1), costUSD: 4, tokens: 0),
            DailyTokenPoint(date: Self.day(1, 31), costUSD: 1, tokens: 0),
            DailyTokenPoint(date: Self.day(2, 14), costUSD: 2, tokens: 0),
        ]

        let buckets = SpendBucket.buckets(from: points, unit: .month, calendar: Self.calendar)

        #expect(buckets.map(\.costUSD) == [5, 2])
        #expect(buckets.map(\.isPartial) == [false, true])
    }

    @Test func spendPeriodsPickTheirBars() {
        #expect(UsagePeriod.last30Days.spendBarUnit == .day)
        #expect(UsagePeriod.last180Days.spendBarUnit == .weekOfYear)
        #expect(UsagePeriod.lastYear.spendBarUnit == .month)
        #expect(UsagePeriod.lastYear.spendTitle == "12 Months")
        #expect(!UsagePeriod.last30Days.isThisMacOnly)
        #expect(UsagePeriod.last90Days.isThisMacOnly)
    }
}
