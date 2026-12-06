//
//  WrappedSummary.swift
//  AgentUsage
//

import Foundation

/// A year-in-review summary of Claude Code usage for the "Wrapped" section.
///
/// Built by ``Builder`` from the Mac's persisted `TokenLogEntry` rows (see
/// `TokenUsageQuerier.fetchWrappedSummary(year:)`). Only Claude Code usage is
/// persisted, so other providers are not part of the year (GitHub #41).
nonisolated struct WrappedSummary: Equatable, Sendable {
    nonisolated struct ModelShare: Identifiable, Equatable, Sendable {
        /// Model name; stable identity for `ForEach`.
        let id: String
        let modelName: String
        let tokens: Int
        let costUSD: Double
        /// Fraction of the year's total tokens, 0...1.
        let fraction: Double
    }

    nonisolated struct MonthPoint: Identifiable, Equatable, Sendable {
        var id: Int { month }
        /// 1...12.
        let month: Int
        let tokens: Int
    }

    let year: Int
    let totalTokens: Int
    let totalCostUSD: Double
    let activeDays: Int
    let longestStreakDays: Int
    let busiestDay: Date
    let busiestDayTokens: Int
    let cacheReadTokens: Int
    let cacheSavingsUSD: Double
    /// Fraction of requests made in fast mode, 0...1.
    let fastModeFraction: Double
    /// Sorted descending by tokens.
    let modelShares: [ModelShare]
    /// Exactly 12 entries, January...December.
    let monthlyTokens: [MonthPoint]

    var topModel: ModelShare? { modelShares.first }
    var busiestMonth: MonthPoint? { monthlyTokens.max { $0.tokens < $1.tokens } }
    var peakMonthlyTokens: Int { monthlyTokens.map(\.tokens).max() ?? 0 }
}

// MARK: - Aggregation

extension WrappedSummary {
    /// Folds usage rows into a ``WrappedSummary`` one at a time, so a year of
    /// rows never has to be held in memory as a second array.
    nonisolated struct Builder {
        /// Models shown individually; the long tail is left out of the breakdown
        /// but still counts towards the totals.
        static let maxModelShares = 5

        let year: Int
        let calendar: Calendar

        private var totalTokens = 0
        private var totalCostUSD = 0.0
        private var cacheReadTokens = 0
        private var cacheSavingsUSD = 0.0
        private var requestCount = 0
        private var fastModeRequestCount = 0
        private var tokensByDay: [Date: Int] = [:]
        private var tokensByMonth = [Int](repeating: 0, count: 12)
        private var byModel: [String: (tokens: Int, costUSD: Double)] = [:]

        init(year: Int, calendar: Calendar = .current) {
            self.year = year
            self.calendar = calendar
        }

        /// Adds one request. Rows outside ``year`` and rows with no tokens are ignored.
        mutating func add(
            timestamp: Date,
            modelName: String,
            totalTokens tokens: Int,
            cacheReadTokens cacheRead: Int,
            costUSD: Double,
            cacheSavingsUSD savings: Double,
            isFastMode: Bool
        ) {
            let components = calendar.dateComponents([.year, .month], from: timestamp)
            guard tokens > 0, components.year == year, let month = components.month else { return }

            totalTokens += tokens
            totalCostUSD += costUSD
            cacheReadTokens += cacheRead
            cacheSavingsUSD += savings
            requestCount += 1
            if isFastMode { fastModeRequestCount += 1 }

            tokensByDay[calendar.startOfDay(for: timestamp), default: 0] += tokens
            tokensByMonth[month - 1] += tokens

            let name = WrappedSummary.displayName(forModel: modelName)
            let existing = byModel[name] ?? (0, 0)
            byModel[name] = (existing.tokens + tokens, existing.costUSD + costUSD)
        }

        /// The finished summary, or `nil` when the year has no usage.
        func build() -> WrappedSummary? {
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
    /// one model share a row: `claude-opus-4-5-20250514` becomes "Claude Opus 4.5".
    nonisolated static func displayName(forModel model: String) -> String {
        var words: [String] = []
        var lastWasVersion = false
        for part in model.split(separator: "-") {
            let isNumber = part.allSatisfy(\.isNumber)
            // An eight-digit part is the snapshot date, not a version.
            if isNumber, part.count == 8 { continue }
            if isNumber, lastWasVersion, let last = words.popLast() {
                words.append("\(last).\(part)")
            } else {
                words.append(isNumber ? String(part) : part.prefix(1).uppercased() + part.dropFirst())
            }
            lastWasVersion = isNumber
        }
        return words.isEmpty ? model : words.joined(separator: " ")
    }
}

#if DEBUG
extension WrappedSummary {
    /// Deterministic sample data for a heavy Claude Code year. Previews only.
    static let mock: WrappedSummary = {
        let year = 2026

        // (name, tokens, costUSD) — fractions are derived so they always agree.
        let rawShares: [(name: String, tokens: Int, cost: Double)] = [
            ("Claude Opus 4.8", 1_320_000_000, 980.40),
            ("Claude Sonnet 4.5", 720_000_000, 178.20),
            ("Claude Haiku 4.5", 300_000_000, 22.10),
            ("Claude Fable 5", 60_000_000, 8.30),
        ]
        let totalTokens = rawShares.reduce(0) { $0 + $1.tokens }
        let modelShares = rawShares.map { entry in
            ModelShare(
                id: entry.name,
                modelName: entry.name,
                tokens: entry.tokens,
                costUSD: entry.cost,
                fraction: totalTokens > 0 ? Double(entry.tokens) / Double(totalTokens) : 0
            )
        }

        // Millions of tokens per calendar month, peaking in March.
        let monthlyMillions = [120, 150, 340, 210, 190, 175, 165, 180, 200, 230, 220, 220]
        let monthlyTokens = monthlyMillions.enumerated().map { index, millions in
            MonthPoint(month: index + 1, tokens: millions * 1_000_000)
        }

        var busiest = DateComponents()
        busiest.year = year
        busiest.month = 3
        busiest.day = 18
        let busiestDay = Calendar(identifier: .gregorian).date(from: busiest)
            ?? Date(timeIntervalSince1970: 0)

        return WrappedSummary(
            year: year,
            totalTokens: totalTokens,
            totalCostUSD: rawShares.reduce(0) { $0 + $1.cost },
            activeDays: 287,
            longestStreakDays: 34,
            busiestDay: busiestDay,
            busiestDayTokens: 28_500_000,
            cacheReadTokens: 1_650_000_000,
            cacheSavingsUSD: 3_820.00,
            fastModeFraction: 0.18,
            modelShares: modelShares,
            monthlyTokens: monthlyTokens
        )
    }()
}
#endif

/// Compact formatting helpers for Wrapped figures.
enum WrappedFormat {
    static func tokens(_ count: Int) -> String {
        let value = Double(count)
        if value >= 1_000_000_000 { return String(format: "%.1fB", value / 1_000_000_000) }
        if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fK", value / 1_000) }
        return "\(count)"
    }

    static func cost(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.maximumFractionDigits = value >= 100 ? 0 : 2
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "$%.2f", value)
    }

    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    static func monthAbbrev(_ month: Int) -> String {
        let symbols = DateFormatter().shortMonthSymbols ?? []
        guard month >= 1, month <= symbols.count else { return "\(month)" }
        return symbols[month - 1]
    }

    static func longDate(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).day())
    }
}
