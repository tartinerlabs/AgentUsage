//
//  WrappedSummary.swift
//  AgentUsageKit
//

import Foundation

/// A year-in-review summary of coding agent usage for the "Wrapped" section.
///
/// Built by ``Builder`` from every enabled provider with local token logs: the
/// Mac's persisted Claude Code history plus this year's Codex and Grok Build logs,
/// read when the summary is built. A Mac shares its summary inside its
/// ``DeviceUsageLedger`` so iPhone and iPad can show it.
public struct WrappedSummary: Codable, Equatable, Sendable {
    public struct ModelShare: Codable, Identifiable, Equatable, Sendable {
        /// Model name; stable identity for `ForEach`.
        public let id: String
        public let modelName: String
        public let tokens: Int
        public let costUSD: Double
        /// Fraction of the year's total tokens, 0...1.
        public let fraction: Double

        public init(id: String, modelName: String, tokens: Int, costUSD: Double, fraction: Double) {
            self.id = id
            self.modelName = modelName
            self.tokens = tokens
            self.costUSD = costUSD
            self.fraction = fraction
        }
    }

    public struct MonthPoint: Codable, Identifiable, Equatable, Sendable {
        public var id: Int { month }
        /// 1...12.
        public let month: Int
        public let tokens: Int

        public init(month: Int, tokens: Int) {
            self.month = month
            self.tokens = tokens
        }
    }

    public let year: Int
    public let totalTokens: Int
    public let totalCostUSD: Double
    public let activeDays: Int
    public let longestStreakDays: Int
    public let busiestDay: Date
    public let busiestDayTokens: Int
    public let cacheReadTokens: Int
    public let cacheSavingsUSD: Double
    /// Fraction of requests made in fast mode, 0...1.
    public let fastModeFraction: Double
    /// Sorted descending by tokens.
    public let modelShares: [ModelShare]
    /// Exactly 12 entries, January...December.
    public let monthlyTokens: [MonthPoint]

    public init(
        year: Int,
        totalTokens: Int,
        totalCostUSD: Double,
        activeDays: Int,
        longestStreakDays: Int,
        busiestDay: Date,
        busiestDayTokens: Int,
        cacheReadTokens: Int,
        cacheSavingsUSD: Double,
        fastModeFraction: Double,
        modelShares: [ModelShare],
        monthlyTokens: [MonthPoint]
    ) {
        self.year = year
        self.totalTokens = totalTokens
        self.totalCostUSD = totalCostUSD
        self.activeDays = activeDays
        self.longestStreakDays = longestStreakDays
        self.busiestDay = busiestDay
        self.busiestDayTokens = busiestDayTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheSavingsUSD = cacheSavingsUSD
        self.fastModeFraction = fastModeFraction
        self.modelShares = modelShares
        self.monthlyTokens = monthlyTokens
    }

    public var topModel: ModelShare? { modelShares.first }
    public var busiestMonth: MonthPoint? { monthlyTokens.max { $0.tokens < $1.tokens } }
    public var peakMonthlyTokens: Int { monthlyTokens.map(\.tokens).max() ?? 0 }
}

// MARK: - Aggregation

extension WrappedSummary {
    /// Folds usage rows into a ``WrappedSummary`` one at a time, so a year of
    /// rows never has to be held in memory as a second array.
    public struct Builder: Sendable {
        /// Models shown individually; the long tail is left out of the breakdown
        /// but still counts towards the totals.
        public static let maxModelShares = 5

        public let year: Int
        public let calendar: Calendar

        private var totalTokens = 0
        private var totalCostUSD = 0.0
        private var cacheReadTokens = 0
        private var cacheSavingsUSD = 0.0
        private var requestCount = 0
        private var fastModeRequestCount = 0
        private var tokensByDay: [Date: Int] = [:]
        private var tokensByMonth = [Int](repeating: 0, count: 12)
        private var byModel: [String: (tokens: Int, costUSD: Double)] = [:]

        public init(year: Int, calendar: Calendar = .current) {
            self.year = year
            self.calendar = calendar
        }

        /// Adds one request. Rows outside ``year`` and rows with no tokens are ignored.
        public mutating func add(
            timestamp: Date,
            modelName: String,
            totalTokens tokens: Int,
            cacheReadTokens cacheRead: Int,
            costUSD: Double,
            cacheSavingsUSD savings: Double,
            isFastMode: Bool
        ) {
            guard tokens > 0 else { return }
            add(
                day: timestamp,
                modelName: modelName,
                totalTokens: tokens,
                cacheReadTokens: cacheRead,
                costUSD: costUSD,
                cacheSavingsUSD: savings,
                requestCount: 1,
                fastModeRequestCount: isFastMode ? 1 : 0
            )
        }

        /// Adds the pre-aggregated requests of one model on one day, as one call or several.
        ///
        /// `day` may be any instant in that local day. `requestCount` and `fastModeRequestCount`
        /// count only requests with tokens, matching the per-request `add`, which skips the rest.
        /// Days outside ``year`` and totals with no tokens are ignored.
        public mutating func add(
            day: Date,
            modelName: String,
            totalTokens tokens: Int,
            cacheReadTokens cacheRead: Int,
            costUSD: Double,
            cacheSavingsUSD savings: Double,
            requestCount requests: Int,
            fastModeRequestCount fastRequests: Int
        ) {
            let components = calendar.dateComponents([.year, .month], from: day)
            guard tokens > 0, components.year == year, let month = components.month else { return }

            totalTokens += tokens
            totalCostUSD += costUSD
            cacheReadTokens += cacheRead
            cacheSavingsUSD += savings
            requestCount += requests
            fastModeRequestCount += fastRequests

            tokensByDay[calendar.startOfDay(for: day), default: 0] += tokens
            tokensByMonth[month - 1] += tokens

            let name = WrappedSummary.displayName(forModel: modelName)
            let existing = byModel[name] ?? (0, 0)
            byModel[name] = (existing.tokens + tokens, existing.costUSD + costUSD)
        }

        /// The finished summary, or `nil` when the year has no usage.
        public func build() -> WrappedSummary? {
            // Ties break on the earlier day so the result does not depend on dictionary order.
            guard let busiest = tokensByDay.max(by: {
                $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key
            }) else {
                return nil
            }

            let shares = byModel
                .map { name, totals in
                    ModelShare(
                        id: name,
                        modelName: name,
                        tokens: totals.tokens,
                        costUSD: totals.costUSD,
                        fraction: Double(totals.tokens) / Double(totalTokens)
                    )
                }
                .sorted { $0.tokens != $1.tokens ? $0.tokens > $1.tokens : $0.modelName < $1.modelName }
                .prefix(Self.maxModelShares)

            return WrappedSummary(
                year: year,
                totalTokens: totalTokens,
                totalCostUSD: totalCostUSD,
                activeDays: tokensByDay.count,
                longestStreakDays: longestStreak(),
                busiestDay: busiest.key,
                busiestDayTokens: busiest.value,
                cacheReadTokens: cacheReadTokens,
                cacheSavingsUSD: cacheSavingsUSD,
                fastModeFraction: Double(fastModeRequestCount) / Double(requestCount),
                modelShares: Array(shares),
                monthlyTokens: tokensByMonth.enumerated().map { MonthPoint(month: $0.offset + 1, tokens: $0.element) }
            )
        }

        private func longestStreak() -> Int {
            var longest = 0
            var current = 0
            var previous: Date?
            for day in tokensByDay.keys.sorted() {
                if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day {
                    current += 1
                } else {
                    current = 1
                }
                longest = max(longest, current)
                previous = day
            }
            return longest
        }
    }

    /// Turns a log model identifier into a readable name, so dated snapshots of
    /// one model share a row: `claude-opus-4-5-20250514` becomes "Claude Opus 4.5"
    /// and `gpt-5.5-codex` becomes "GPT 5.5 Codex".
    public static func displayName(forModel model: String) -> String {
        var words: [String] = []
        var lastWasVersion = false
        for part in model.split(separator: "-") {
            let isNumber = part.allSatisfy(\.isNumber)
            // An eight-digit part is the snapshot date, not a version.
            if isNumber, part.count == 8 { continue }
            if isNumber, lastWasVersion, let last = words.popLast() {
                words.append("\(last).\(part)")
            } else {
                words.append(Self.displayWord(part, isNumber: isNumber))
            }
            lastWasVersion = isNumber
        }
        return words.isEmpty ? model : words.joined(separator: " ")
    }

    /// Acronyms stay upper-case; any other word is capitalised.
    private static func displayWord(_ part: Substring, isNumber: Bool) -> String {
        if isNumber { return String(part) }
        if part.lowercased() == "gpt" { return "GPT" }
        return part.prefix(1).uppercased() + part.dropFirst()
    }
}
