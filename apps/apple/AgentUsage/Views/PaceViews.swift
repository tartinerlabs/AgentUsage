//
//  PaceViews.swift
//  AgentUsage
//
//  Shared forecast and provider headings for the dashboard and popover.
//

import SwiftUI
import AgentUsageKit

extension EnvironmentValues {
    /// Grey for small text in views the popover shares. The popover sets a stronger one.
    @Entry var secondaryText = Color.secondary
}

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

// MARK: - Provider details

extension UsageViewModel {
    /// Banked limit resets that have not expired; nil when there are none.
    func bankedResets(for provider: Provider, now: Date) -> RateLimitResetCredits? {
        #if os(macOS)
        // A banked reset's deadline holds even while Claude has no live limits.
        if provider == .claude { return claudeBankedResets(now: now) }
        #endif
        return usageSnapshot(for: provider)
            .flatMap { ProviderDetailView.resetCredits(in: $0, now: now) }?
            .removingExpired(at: now)
    }

    /// "$97.31 API cost today · 1 limit reset, expires 15:59", under a provider's limits.
    /// Extra usage joins it until it is being billed, when it has a row of its own.
    func providerSummary(for provider: Provider, now: Date) -> String? {
        let detail = providerDetail(for: provider)
        let snapshot = usageSnapshot(for: provider)
        return Self.providerSummary(
            costToday: detail?.hasTokenUsage == true ? detail?.today.costUSD : nil,
            resets: bankedResets(for: provider, now: now),
            extraUsage: showExtraUsageIndicators && snapshot?.isBillingExtraUsage == false ? snapshot?.extraUsage : nil,
            credits: snapshot?.creditBalance,
            now: now
        )
    }

    /// Says only what there is: nothing is shown as 0, or as an amount that rounds to it.
    nonisolated static func providerSummary(
        costToday: Double?,
        resets: RateLimitResetCredits?,
        extraUsage: ExtraUsageCost?,
        credits: CreditBalance?,
        now: Date,
        locale: Locale = .current
    ) -> String? {
        var parts: [String] = []
        if let costToday, costToday > 0.005 {
            let cost = costToday.formatted(.currency(code: "USD").presentation(.narrow).locale(locale))
            parts.append("\(cost) API cost today")
        }
        if let resets, resets.availableCount > 0 {
            let count = resets.availableCount
            var text = "\(count) limit \(count == 1 ? "reset" : "resets")"
            if let soonest = resets.soonestExpiration {
                let expiring = resets.expirations.filter { $0 == soonest }.count
                text += expiring == count ? ", " : ", \(expiring) "
                text += "\(expiring == 1 ? "expires" : "expire") \(UsageWindow.resetClockLabel(for: soonest, now: now, locale: locale))"
            }
            parts.append(text)
        }
        if let extraUsage, extraUsage.used > 0.005 {
            parts.append("\(extraUsage.formattedUsed) of \(extraUsage.formattedLimit) extra usage")
        }
        if let credits {
            if credits.isUnlimited {
                parts.append("Unlimited credits")
            } else if let remaining = credits.remaining, remaining.isFinite, remaining > 0.005 {
                parts.append("\(remaining.formatted(.number.precision(.fractionLength(0...2)).locale(locale))) credits")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "just now" or "2 min. ago": how old the limits on screen are. Under a minute has no
    /// seconds, because the screens tick once a minute.
    func limitsAge(now: Date) -> String? {
        #if os(macOS)
        let fetchedAt = displayedFetchDate(now: now)
        #else
        // The Mac doesn't share which providers are failing, so this is the oldest of the limits
        // that look live. The others say their own age beside their name.
        let fetchedAt = availableProviderSnapshots
            .filter { status(for: $0.provider, now: now) == .fresh }
            .map(\.fetchedAt)
            .min()
        #endif
        return fetchedAt.map {
            now.timeIntervalSince($0) < 60 ? "just now" : DateFormatters.relativeDescription(from: $0, to: now)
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
            QuietHeadline(title: "Waiting for updated limits", systemImage: "clock.arrow.circlepath")
        }
    }

    /// One thing the rows below do not say, or nothing.
    private func note(for verdict: UsageVerdict) -> String? {
        switch verdict {
        case .noData, .allClear:
            return nil
        case let .runsOutEarly(provider, window, runOut):
            guard canUseReset(for: window, of: provider, at: max(runOut, now)) else { return nil }
            return "You can use a limit reset \(runOut > now ? "then" : "now")."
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
        viewModel.bankedResets(for: provider, now: now)?.canRefill(window, at: date, now: now) == true
    }
}

/// The headline's look: the pace symbol, one line, and at most one note.
struct VerdictView: View {
    @Environment(\.secondaryText) private var secondaryText
    let verdict: UsageVerdict
    var note: String?
    var now: Date = Date()
    var font: Font = .title3

    var body: some View {
        switch verdict {
        case .noData:
            QuietHeadline(title: "Waiting for live limits", systemImage: "clock")
        case .allClear:
            QuietHeadline(title: "All limits on track", systemImage: "checkmark.circle")
        case let .runsOutEarly(provider, window, runOut):
            let forecast = runOut > now
                ? "runs out about \(UsageWindow.resetClockLabel(for: runOut, now: now))"
                : "may have run out"
            warning("\(Self.name(of: window, provider)) \(forecast)", pace: .runsOutEarly)
        case let .limitReached(provider, window):
            warning("\(Self.name(of: window, provider)) limit reached", pace: .limitReached)
        }
    }

    /// "Claude", or "Claude Fable" when Claude still works without that limit.
    static func name(of window: UsageWindow, _ provider: Provider) -> String {
        [provider.displayName, window.sideLimitName].compactMap(\.self).joined(separator: " ")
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
                if let note {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(secondaryText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The headline while nothing needs attention.
private struct QuietHeadline: View {
    @Environment(\.secondaryText) private var secondaryText
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
            .foregroundStyle(secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Provider header

/// The provider icon, name and plan above its rows.
struct ProviderPaceHeader: View {
    @Environment(\.secondaryText) private var secondaryText
    let provider: Provider
    var planName: String?

    var body: some View {
        HStack(spacing: 8) {
            ProviderIcon(provider, size: 20)
            // The plan moves under the name when the text is too large to share a line.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { nameAndPlan }
                VStack(alignment: .leading, spacing: 2) { nameAndPlan }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var nameAndPlan: some View {
        Text(provider.displayName)
            .font(.headline)
        if let planName {
            Text(planName)
                .font(.subheadline)
                .foregroundStyle(secondaryText)
        }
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
