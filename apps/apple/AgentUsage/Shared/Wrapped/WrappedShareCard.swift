//
//  WrappedShareCard.swift
//  AgentUsage
//

import AgentUsageKit
import Charts
import SwiftUI

/// A branded, fixed-layout story card summarizing the year, rendered to an
/// image for social sharing via `ImageRenderer`.
///
/// Uses solid ink fills at a few opacities only — no gradients or shadows — so
/// it renders deterministically offscreen and reads the same in every
/// appearance. The colour scheme is pinned to light because the brand ground
/// (Pampas) is a fixed sRGB value that does not adapt to dark mode.
struct WrappedShareCard: View {
    let summary: WrappedSummary

    /// Natural design size in points. `ImageRenderer.scale` controls output pixels
    /// (scale 3 → 1080×1920, the 9:16 story ratio).
    static let size = CGSize(width: 360, height: 640)

    /// Models drawn individually in the share bar; the rest fold into "Other".
    private static let namedModels = 3

    private let ink = Color(red: 0.11, green: 0.11, blue: 0.12)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            headline
            monthlyChart
            modelBar
            activityRow
            statChips
            Spacer(minLength: 0)
            footer
        }
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Constants.brandBackground)
        .foregroundStyle(ink)
        .environment(\.colorScheme, .light)
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude Wrapped")
                    .font(.system(size: 12, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(ink.opacity(0.55))
                Text(String(summary.year))
                    .font(.system(size: 40, weight: .bold, design: .rounded))
            }
            Spacer()
            Image(systemName: "gift")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(ink.opacity(0.55))
        }
    }

    private var headline: some View {
        HStack(alignment: .top, spacing: 12) {
            bigStat(WrappedFormat.tokens(summary.totalTokens), "tokens")
            bigStat(WrappedFormat.cost(summary.totalCostUSD), "spent")
        }
    }

    private var monthlyChart: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel(
                summary.busiestMonth.map { "By month · peak in \(WrappedFormat.monthAbbrev($0.month))" } ?? "By month"
            )
            Chart(summary.monthlyTokens) { point in
                BarMark(
                    x: .value("Month", WrappedFormat.monthAbbrev(point.month)),
                    y: .value("Tokens", point.tokens)
                )
                .foregroundStyle(point.tokens == summary.peakMonthlyTokens && point.tokens > 0 ? ink : ink.opacity(0.22))
                .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let key = value.as(String.self) {
                            Text(String(key.prefix(1)))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(ink.opacity(0.5))
                        }
                    }
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 96)
        }
    }

    private var modelBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Models")
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(Array(modelSegments.enumerated()), id: \.offset) { index, segment in
                        Rectangle()
                            .fill(shade(index))
                            .frame(width: max(2, (geometry.size.width - CGFloat(modelSegments.count - 1) * 2) * segment.fraction))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .frame(height: 14)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(modelSegments.enumerated()), id: \.offset) { index, segment in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(shade(index))
                            .frame(width: 10, height: 10)
                        Text(segment.name)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(WrappedFormat.percent(segment.fraction))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink.opacity(0.6))
                    }
                }
            }
        }
    }

    private var activityRow: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(ink.opacity(0.12), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: activeFraction)
                    .stroke(ink, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(summary.activeDays)")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text("days")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(ink.opacity(0.55))
                }
            }
            .padding(4)
            .frame(width: 84, height: 84)

            VStack(alignment: .leading, spacing: 6) {
                Text("Active on \(WrappedFormat.percent(activeFraction)) of the year")
                    .font(.system(size: 13, weight: .semibold))
                Label("\(summary.longestStreakDays)-day streak", systemImage: "flame.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ink.opacity(0.7))
                Label(
                    "Busiest: \(WrappedFormat.longDate(summary.busiestDay))",
                    systemImage: "calendar"
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ink.opacity(0.7))
            }
        }
    }

    private var statChips: some View {
        HStack(spacing: 8) {
            chip(WrappedFormat.cost(summary.cacheSavingsUSD), "cache savings")
            chip(WrappedFormat.tokens(summary.busiestDayTokens), "busiest day")
            chip(WrappedFormat.percent(summary.fastModeFraction), "fast mode")
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "gift")
            Text(Constants.appDisplayName)
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(ink.opacity(0.5))
    }

    // MARK: - Building blocks

    private func bigStat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .textCase(.uppercase)
                .tracking(0.5)
                .foregroundStyle(ink.opacity(0.55))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.5)
            .foregroundStyle(ink.opacity(0.55))
    }

    private func chip(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(ink.opacity(0.55))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    /// Darkest for the top model, lighter for each one after.
    private func shade(_ index: Int) -> Color {
        let opacities = [1.0, 0.6, 0.35, 0.16]
        return ink.opacity(opacities[min(index, opacities.count - 1)])
    }

    // MARK: - Derived values

    private struct Segment {
        let name: String
        let fraction: Double
    }

    /// The top models plus an "Other" slice, so the bar always fills to the
    /// whole year even though the summary keeps only its top few models.
    private var modelSegments: [Segment] {
        let named = summary.modelShares.prefix(Self.namedModels).map {
            Segment(name: $0.modelName, fraction: $0.fraction)
        }
        let rest = 1 - named.reduce(0) { $0 + $1.fraction }
        return rest >= 0.005 ? named + [Segment(name: "Other", fraction: rest)] : named
    }

    private var activeFraction: Double {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: summary.year)) ?? Date()
        let days = calendar.range(of: .day, in: .year, for: start)?.count ?? 365
        return min(1, Double(summary.activeDays) / Double(days))
    }
}

#if DEBUG
#Preview {
    WrappedShareCard(summary: .mock)
}
#endif
