import Foundation
import Testing
import AgentUsageKit
@testable import AgentUsage

@Suite("Wrapped summary aggregation")
struct WrappedSummaryTests {
    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func add(
        to builder: inout WrappedSummary.Builder,
        _ timestamp: Date,
        model: String = "claude-opus-4-5-20250514",
        tokens: Int = 100,
        cacheRead: Int = 0,
        cost: Double = 1,
        savings: Double = 0,
        fast: Bool = false
    ) {
        builder.add(
            timestamp: timestamp,
            modelName: model,
            totalTokens: tokens,
            cacheReadTokens: cacheRead,
            costUSD: cost,
            cacheSavingsUSD: savings,
            isFastMode: fast
        )
    }

    @Test func returnsNilForAYearWithNoUsage() {
        var builder = WrappedSummary.Builder(year: 2026, calendar: utcCalendar)
        add(to: &builder, date(2025, 12, 31))
        add(to: &builder, date(2026, 3, 1), tokens: 0)

        #expect(builder.build() == nil)
    }

    @Test func totalsOnlyCountTheRequestedYear() throws {
        var builder = WrappedSummary.Builder(year: 2026, calendar: utcCalendar)
        add(to: &builder, date(2025, 12, 31, hour: 23), tokens: 999, cost: 99)
        add(to: &builder, date(2026, 1, 1, hour: 0), tokens: 100, cacheRead: 40, cost: 1.5, savings: 0.25)
        add(to: &builder, date(2026, 12, 31, hour: 23), tokens: 300, cacheRead: 60, cost: 2.5, savings: 0.5, fast: true)
        add(to: &builder, date(2027, 1, 1, hour: 0), tokens: 999, cost: 99)

        let summary = try #require(builder.build())

        #expect(summary.year == 2026)
        #expect(summary.totalTokens == 400)
        #expect(summary.totalCostUSD == 4)
        #expect(summary.cacheReadTokens == 100)
        #expect(summary.cacheSavingsUSD == 0.75)
        #expect(summary.fastModeFraction == 0.5)
        #expect(summary.monthlyTokens.count == 12)
        #expect(summary.monthlyTokens.first?.tokens == 100)
        #expect(summary.monthlyTokens.last?.tokens == 300)
        #expect(summary.busiestMonth?.month == 12)
    }

    @Test func countsActiveDaysLongestStreakAndBusiestDay() throws {
        var builder = WrappedSummary.Builder(year: 2026, calendar: utcCalendar)
        // A two-day run, a gap, then a three-day run that crosses a month boundary.
        for (month, day) in [(3, 1), (3, 2), (3, 30), (3, 31), (4, 1)] {
            add(to: &builder, date(2026, month, day))
        }
        add(to: &builder, date(2026, 3, 31, hour: 20), tokens: 500)

        let summary = try #require(builder.build())

        #expect(summary.activeDays == 5)
        #expect(summary.longestStreakDays == 3)
        #expect(summary.busiestDay == utcCalendar.startOfDay(for: date(2026, 3, 31)))
        #expect(summary.busiestDayTokens == 600)
    }

    @Test func mergesDatedSnapshotsAndRanksModelsByTokens() throws {
        var builder = WrappedSummary.Builder(year: 2026, calendar: utcCalendar)
        add(to: &builder, date(2026, 5, 1), model: "claude-sonnet-4-5-20250929", tokens: 100, cost: 1)
        add(to: &builder, date(2026, 5, 2), model: "claude-opus-4-5-20250514", tokens: 200, cost: 4)
        add(to: &builder, date(2026, 5, 3), model: "claude-opus-4-5-20251101", tokens: 100, cost: 2)

        let summary = try #require(builder.build())

        #expect(summary.modelShares.map(\.modelName) == ["Claude Opus 4.5", "Claude Sonnet 4.5"])
        #expect(summary.topModel?.tokens == 300)
        #expect(summary.topModel?.costUSD == 6)
        #expect(summary.topModel?.fraction == 0.75)
    }

    @Test func keepsOnlyTheTopModelsButCountsAllInTotals() throws {
        var builder = WrappedSummary.Builder(year: 2026, calendar: utcCalendar)
        for index in 1...7 {
            add(to: &builder, date(2026, 6, index), model: "model-\(index)", tokens: index * 10)
        }

        let summary = try #require(builder.build())

        #expect(summary.modelShares.count == WrappedSummary.Builder.maxModelShares)
        #expect(summary.modelShares.first?.modelName == "Model 7")
        #expect(summary.totalTokens == 280)
    }

    @Test func travelsInsideADeviceLedger() throws {
        var builder = WrappedSummary.Builder(year: 2026, calendar: utcCalendar)
        add(to: &builder, date(2026, 5, 1), tokens: 100, cacheRead: 40, cost: 1.5, savings: 0.25, fast: true)
        let summary = try #require(builder.build())
        let ledger = DeviceUsageLedger(
            deviceID: "mac-1",
            deviceName: "Studio",
            anchorDay: "2026-05-01",
            publishedAt: date(2026, 5, 1),
            providers: [],
            wrapped: summary
        )

        let decoded = try JSONDecoder().decode(DeviceUsageLedger.self, from: JSONEncoder().encode(ledger))

        #expect(decoded.wrapped == summary)
    }

    @Test func picksTheLatestYearThenTheBiggestMac() throws {
        func ledger(_ name: String, year: Int?, tokens: Int = 0) throws -> DeviceUsageLedger {
            var summary: WrappedSummary?
            if let year {
                var builder = WrappedSummary.Builder(year: year, calendar: utcCalendar)
                add(to: &builder, date(year, 2, 1), tokens: tokens)
                summary = try #require(builder.build())
            }
            return DeviceUsageLedger(
                deviceID: name, deviceName: name, anchorDay: "2026-02-01",
                publishedAt: date(2026, 2, 1), providers: [], wrapped: summary
            )
        }
        let ledgers = [
            try ledger("Old", year: 2025, tokens: 900),
            try ledger("Small", year: 2026, tokens: 100),
            try ledger("Big", year: 2026, tokens: 500),
            try ledger("None", year: nil),
        ]

        #expect(DeviceUsageMerge.wrapped(from: ledgers)?.deviceName == "Big")
        #expect(DeviceUsageMerge.wrapped(from: [ledgers[3]]) == nil)
    }

    @Test func ledgersFromOlderMacsDecodeWithoutWrapped() throws {
        let json = #"{"deviceID":"mac-1","deviceName":"Studio","anchorDay":"2026-05-01","publishedAt":0,"providers":[]}"#

        let decoded = try JSONDecoder().decode(DeviceUsageLedger.self, from: Data(json.utf8))

        #expect(decoded.wrapped == nil)
    }

    @Test(arguments: [
        ("claude-opus-4-5-20250514", "Claude Opus 4.5"),
        ("claude-3-5-sonnet-20241022", "Claude 3.5 Sonnet"),
        ("claude-fable-5-2", "Claude Fable 5.2"),
        ("claude-haiku-4", "Claude Haiku 4"),
        ("gpt-5.5-codex", "GPT 5.5 Codex"),
        ("grok-4.6", "Grok 4.6"),
        ("<synthetic>", "<synthetic>"),
    ])
    func formatsModelNames(model: String, expected: String) {
        #expect(WrappedSummary.displayName(forModel: model) == expected)
    }
}
