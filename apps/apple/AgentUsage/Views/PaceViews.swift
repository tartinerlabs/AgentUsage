//
//  PaceViews.swift
//  AgentUsage
//
//  Shared forecast and provider headings for the dashboard and popover.
//

import SwiftUI
import AgentUsageKit

// MARK: - Verdict

/// Never project from stale data or declare all providers healthy when one is unavailable.
struct UsageOutlook: View {
    @Environment(UsageViewModel.self) private var viewModel
    let snapshots: [ProviderUsageSnapshot]
    let now: Date
    var font: Font = .title

    var body: some View {
        let current = snapshots.filter { viewModel.status(for: $0.provider, now: now) == .fresh }
        let verdict = UsageCalculations.verdict(for: current, asOf: now)
        if current.count != snapshots.count && (verdict.pace == nil || verdict.pace == .onTrack) {
            Label("Waiting for updated limits", systemImage: "clock.arrow.circlepath")
                .font(.headline)
                .foregroundStyle(.secondary)
        } else {
            VerdictView(verdict: verdict, now: now, font: font,
                        showExtraUsage: viewModel.showExtraUsageIndicators)
        }
    }
}

/// The headline: whether every limit lasts to its reset, led by the pace symbol.
/// One component for the popover, the Mac window, iPad and iPhone.
struct VerdictView: View {
    let verdict: UsageVerdict
    var now: Date = Date()
    var font: Font = .title
    /// Follows the "Extra Usage Indicators" setting, as `UsageRowView` does.
    var showExtraUsage: Bool = true
    var showsCountdown = true

    var body: some View {
        if showsCountdown, case .allClear = verdict {
            Label("All limits on track", systemImage: "checkmark.circle")
                .font(.headline)
                .foregroundStyle(.secondary)
        } else {
            headline
        }
    }

    private var headline: some View {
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

    /// Show a relative estimate alongside the provider name.
    private var title: String {
        switch verdict {
        case .noData:
            showsCountdown ? "Waiting for live limits" : "No usage yet"
        case .allClear:
            "No limit runs out early"
        case let .runsOutEarly(provider, _, runOut) where !showsCountdown:
            "\(provider.displayName) runs out about \(UsageWindow.resetClockLabel(for: runOut, now: now))"
        case let .runsOutEarly(provider, _, runOut):
            "\(provider.displayName) may run out \(remaining(until: runOut))"
        case let .limitReached(provider, _):
            "\(provider.displayName) limit reached"
        }
    }

    private func remaining(until date: Date) -> String {
        if date.timeIntervalSince(now) < 60 { return "in under a minute" }
        let interval = (now..<date).formatted(.components(style: .abbreviated, fields: [.day, .hour, .minute]))
        return "in \(interval)"
    }

    /// The window and its reset: "Current session, at this pace. Resets 4:52 pm."
    private var detail: String {
        switch verdict {
        case .noData:
            "Limits appear after the first update."
        case .allClear:
            "At the current pace."
        case let .runsOutEarly(_, window, _) where !showsCountdown:
            "\(window.limitName), at this pace. \(window.resetClockText(at: now))."
        case let .runsOutEarly(_, window, runOut):
            "\(window.limitName) · Estimated limit at \(UsageWindow.resetClockLabel(for: runOut, now: now)). \(window.resetClockText(at: now))."
        case let .limitReached(_, window) where showExtraUsage && window.isUsingExtraUsage && window.hasResetDate:
            "Extra usage is billing until it resets at \(UsageWindow.resetClockLabel(for: window.resetsAt, now: now))."
        case let .limitReached(_, window) where showsCountdown && window.showsResetCountdown(at: now):
            "\(window.limitName) resets \(remaining(until: window.resetsAt)) · \(UsageWindow.resetClockLabel(for: window.resetsAt, now: now))"
        case let .limitReached(_, window):
            "\(window.limitName). \(window.resetClockText(at: now))."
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

    static let grok = ProviderUsageSnapshot(
        provider: .grok,
        windows: [window("grokWeekly", "Weekly limit", utilization: 100, elapsed: 0.69, hours: 168)],
        planName: "SuperGrok",
        fetchedAt: now
    )

    static let all = [claude, codex, grok]

    static let extraUsage = window("session", "Current session", utilization: 112, elapsed: 0.8, hours: 5)
}

#Preview("Verdicts") {
    let data = PaceViewsPreviewData.self
    VStack(alignment: .leading, spacing: 20) {
        VerdictView(verdict: UsageCalculations.verdict(for: [data.claude, data.codex], asOf: data.now), now: data.now)
        VerdictView(verdict: UsageCalculations.verdict(for: data.all, asOf: data.now), now: data.now)
        VerdictView(verdict: .limitReached(provider: .claude, window: data.extraUsage), now: data.now)
        VerdictView(verdict: .noData, now: data.now, font: .title3)
    }
    .padding()
    .frame(width: 420)
}

#endif
