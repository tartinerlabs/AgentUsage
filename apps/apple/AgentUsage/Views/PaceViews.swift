//
//  PaceViews.swift
//  AgentUsage
//
//  Shared forecast and provider headings for the dashboard and popover.
//

import SwiftUI
import AgentUsageKit

// MARK: - Headline

extension UsageViewModel {
    /// What the headline says, or nil while a provider's data is out of date and no other limit
    /// needs attention. Never projects from stale data or declares every provider healthy when
    /// one is unavailable.
    func verdict(for snapshots: [ProviderUsageSnapshot], now: Date) -> UsageVerdict? {
        let current = snapshots.filter { status(for: $0.provider, now: now) == .fresh }
        let verdict = UsageCalculations.verdict(for: current, asOf: now)
        let needsAttention = verdict.pace != nil && verdict.pace != .onTrack
        return needsAttention || current.count == snapshots.count ? verdict : nil
    }
}

nonisolated extension UsageVerdict {
    /// The limit the headline is about, when it belongs to this provider.
    func limit(of provider: Provider) -> UsageWindow? {
        switch self {
        case .noData, .allClear: nil
        case let .runsOutEarly(named, window, _), let .limitReached(named, window):
            named == provider ? window : nil
        }
    }
}

/// The headline for the popover, the Mac window, iPad and iPhone: the limit that needs
/// attention first, and what to do about it.
struct UsageOutlook: View {
    @Environment(UsageViewModel.self) private var viewModel
    let snapshots: [ProviderUsageSnapshot]
    let now: Date
    var font: Font = .title3

    var body: some View {
        if let verdict = viewModel.verdict(for: snapshots, now: now) {
            VerdictView(verdict: verdict, note: note(for: verdict), now: now, font: font)
        } else {
            VerdictView.quiet("Waiting for updated limits", systemImage: "clock.arrow.circlepath")
        }
    }

    /// One thing the rows below do not say, or nothing.
    private func note(for verdict: UsageVerdict) -> String? {
        switch verdict {
        case .noData, .allClear:
            return nil
        case let .runsOutEarly(provider, window, runOut):
            return canUseReset(for: window, of: provider, at: runOut) ? "You can use a limit reset then." : nil
        case let .limitReached(provider, window):
            if canUseReset(for: window, of: provider, at: now) { return "You can use a limit reset now." }
            if viewModel.showExtraUsageIndicators, window.isUsingExtraUsage { return "Extra usage is being billed." }
            guard window.showsResetCountdown(at: now) else { return nil }
            if window.resetsAt.timeIntervalSince(now) < 60 { return "Resets in under a minute." }
            let countdown = (now..<window.resetsAt).formatted(.components(style: .abbreviated, fields: [.hour, .minute]))
            return "Resets in \(countdown)."
        }
    }

    private func canUseReset(for window: UsageWindow, of provider: Provider, at date: Date) -> Bool {
        #if os(macOS)
        if provider == .claude {
            return viewModel.claudeBankedResets(now: now)?.canRefill(window, at: date, now: now) == true
        }
        #endif
        guard let snapshot = snapshots.first(where: { $0.provider == provider }) else { return false }
        return ProviderDetailView.resetCredits(in: snapshot, now: now)?.canRefill(window, at: date, now: now) == true
    }
}

/// The headline's look: the pace symbol, one line, and at most one note.
struct VerdictView: View {
    let verdict: UsageVerdict
    var note: String?
    var now: Date = Date()
    var font: Font = .title3

    var body: some View {
        switch verdict {
        case .noData:
            Self.quiet("Waiting for live limits", systemImage: "clock")
        case .allClear:
            Self.quiet("All limits on track", systemImage: "checkmark.circle")
        case let .runsOutEarly(provider, window, runOut):
            warning("\(Self.name(of: window, provider)) runs out about \(UsageWindow.resetClockLabel(for: runOut, now: now))", pace: .runsOutEarly)
        case let .limitReached(provider, window):
            warning("\(Self.name(of: window, provider)) limit reached", pace: .limitReached)
        }
    }

    /// "Claude", or "Claude Fable" when Claude still works without that limit.
    static func name(of window: UsageWindow, _ provider: Provider) -> String {
        [provider.displayName, window.sideLimitName].compactMap(\.self).joined(separator: " ")
    }

    static func quiet(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private func warning(_ title: String, pace: AgentUsageKit.Pace) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: pace.symbol)
                .font(font)
                .foregroundStyle(pace.tint)
                .accessibilityHidden(true) // The title carries the meaning.
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(font)
                    .bold()
                    // Plain colours, so a section header's own styling can't dim them.
                    .foregroundStyle(Color.primary)
                if let note {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Provider header

/// The provider icon and name above its rows.
struct ProviderPaceHeader: View {
    let provider: Provider

    var body: some View {
        HStack(spacing: 8) {
            ProviderIcon(provider, size: 20)
            Text(provider.displayName)
                .font(.headline)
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
        VerdictView(
            verdict: UsageCalculations.verdict(for: [data.claude, data.codex], asOf: data.now),
            note: "You can use a limit reset then.",
            now: data.now
        )
        VerdictView(verdict: UsageCalculations.verdict(for: data.all, asOf: data.now), now: data.now)
        VerdictView(verdict: .limitReached(provider: .claude, window: data.extraUsage), note: "Extra usage is being billed.")
        VerdictView(verdict: .allClear)
        VerdictView(verdict: .noData)
    }
    .padding()
    .frame(width: 420)
}

#endif
