//
//  PaceViews.swift
//  AgentUsage
//
//  The verdict headline and the provider header and one-line summary that sit
//  around the pace rows. Named apart from the redesign previews' mock types.
//

import SwiftUI
import AgentUsageKit

// MARK: - Verdict

/// The headline: whether every limit lasts to its reset, led by the pace symbol.
/// One component for the popover, the Mac window, iPad and iPhone.
struct VerdictView: View {
    let verdict: UsageVerdict
    var now: Date = Date()
    var font: Font = .title
    /// Follows the "Extra Usage Indicators" setting, as `UsageRowView` does.
    var showExtraUsage: Bool = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let pace = verdict.pace {
                Image(systemName: pace.symbol)
                    .font(font)
                    .foregroundStyle(pace.tint)
                    .accessibilityHidden(true) // The title carries the meaning.
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(font)
                    .bold()
                    // Plain colours, so a section header's own styling can't dim them.
                    .foregroundStyle(Color.primary)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// "Claude runs out about 3:40 pm", "Grok limit reached".
    private var title: String {
        switch verdict {
        case .noData:
            "No usage yet"
        case .allClear:
            "No limit runs out early"
        case let .runsOutEarly(provider, _, runOut):
            "\(provider.displayName) runs out about \(UsageWindow.resetClockLabel(for: runOut, now: now))"
        case let .limitReached(provider, _):
            "\(provider.displayName) limit reached"
        }
    }

    /// The window and its reset: "Current session, at this pace. Resets 4:52 pm."
    private var detail: String {
        switch verdict {
        case .noData:
            "Limits appear after the first update."
        case .allClear:
            "At the current pace."
        case let .runsOutEarly(_, window, _):
            "\(window.displayName), at this pace. \(window.resetClockText(at: now))."
        case let .limitReached(_, window) where showExtraUsage && window.isUsingExtraUsage && window.hasResetDate:
            "Extra usage is billing until it resets at \(UsageWindow.resetClockLabel(for: window.resetsAt, now: now))."
        case let .limitReached(_, window):
            "\(window.displayName). \(window.resetClockText(at: now))."
        }
    }
}

// MARK: - Provider header

/// The provider icon, name and plan above an expanded provider's rows.
struct ProviderPaceHeader: View {
    let provider: Provider
    var planName: String?

    var body: some View {
        HStack(spacing: 8) {
            ProviderIcon(provider, size: 20)
            Text(provider.displayName)
                .font(.headline)
            if let planName {
                Text(planName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Provider summary

/// One line for a provider that is not expanded: its tightest window's pace
/// symbol and value, or the reset time once the limit is reached.
struct ProviderPaceSummary: View {
    let snapshot: ProviderUsageSnapshot
    var now: Date = Date()

    var body: some View {
        HStack(spacing: 8) {
            ProviderIcon(snapshot.provider, size: 20)
            Text(snapshot.provider.displayName)
            Spacer()
            if let pace {
                Image(systemName: pace.symbol)
                    .foregroundStyle(pace.tint)
            }
            Text(valueText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(snapshot.provider.displayName)
        .accessibilityValue(accessibilityValue)
    }

    private var tightest: UsageWindow? {
        UsageCalculations.tightestWindow(in: snapshot, asOf: now)
    }

    private var pace: AgentUsageKit.Pace? {
        tightest?.pace(at: now)
    }

    /// "82%", "$112 of $250", "Resets Tue 6 pm" at the limit, "–" with no live window.
    private var valueText: String {
        guard let tightest else { return "–" }
        if pace == .limitReached { return tightest.resetClockText(at: now) }
        if let budget = tightest.budget {
            return "\(budget.formattedUsed) of \(budget.formattedLimit)"
        }
        return "\(min(tightest.percentUsed, 100))%"
    }

    private var accessibilityValue: String {
        guard let tightest else { return "waiting for update" }
        let words = tightest.paceLabel(at: now) ?? ""
        return "\(tightest.displayName), \(words), \(valueText)"
    }
}

// MARK: - Previews

#if DEBUG
private enum PaceViewsPreviewData {
    static let now = Date()

    static func window(
        _ id: UsageWindowID,
        _ name: String,
        utilization: Double,
        elapsed: Double,
        hours: Double
    ) -> UsageWindow {
        let duration = hours * 60 * 60
        return UsageWindow(
            utilization: utilization,
            resetsAt: now.addingTimeInterval(duration * (1 - elapsed)),
            windowID: id,
            displayName: name,
            totalDuration: duration
        )
    }

    static let claude = ProviderUsageSnapshot(
        provider: .claude,
        windows: [
            window("session", "Current session", utilization: 82, elapsed: 0.61, hours: 5),
            window("opus", "All models", utilization: 44, elapsed: 0.57, hours: 168),
        ],
        planName: "Max 20x",
        fetchedAt: now
    )

    static let codex = ProviderUsageSnapshot(
        provider: .codex,
        windows: [
            window("codexFiveHour", "5-hour limit", utilization: 12, elapsed: 0.4, hours: 5),
            window("codexWeekly", "Weekly limit", utilization: 31, elapsed: 0.74, hours: 168),
        ],
        planName: "Pro",
        fetchedAt: now
    )

    static let cursor = ProviderUsageSnapshot(
        provider: .cursor,
        windows: [window("total", "Total usage", utilization: 45, elapsed: 0.19, hours: 720)],
        planName: "Pro",
        fetchedAt: now
    )

    static let grok = ProviderUsageSnapshot(
        provider: .grok,
        windows: [window("grokWeekly", "Weekly limit", utilization: 100, elapsed: 0.69, hours: 168)],
        planName: "SuperGrok",
        fetchedAt: now
    )

    static let all = [claude, codex, cursor, grok]

    static let extraUsage = window("session", "Current session", utilization: 112, elapsed: 0.8, hours: 5)
}

#Preview("Verdicts") {
    let data = PaceViewsPreviewData.self
    VStack(alignment: .leading, spacing: 20) {
        VerdictView(verdict: UsageCalculations.verdict(for: [data.claude, data.codex], asOf: data.now), now: data.now)
        VerdictView(verdict: UsageCalculations.verdict(for: data.all, asOf: data.now), now: data.now)
        VerdictView(verdict: UsageCalculations.verdict(for: [data.codex, data.cursor], asOf: data.now), now: data.now)
        VerdictView(verdict: .limitReached(provider: .claude, window: data.extraUsage), now: data.now)
        VerdictView(verdict: .noData, now: data.now, font: .title3)
    }
    .padding()
    .frame(width: 420)
}

#Preview("Provider header and summaries") {
    let data = PaceViewsPreviewData.self
    List {
        Section {
            ForEach(data.all) { snapshot in
                ProviderPaceSummary(snapshot: snapshot, now: data.now)
            }
        } header: {
            ProviderPaceHeader(provider: .claude, planName: data.claude.planName)
        }
    }
    .frame(width: 380, height: 320)
}
#endif
