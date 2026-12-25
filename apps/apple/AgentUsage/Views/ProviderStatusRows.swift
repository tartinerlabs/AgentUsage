//
//  ProviderStatusRows.swift
//  AgentUsage
//
//  Rows that sit beside the limit rows: the neutral freshness caption, the banked limit
//  resets and the extra-usage meter. One design for every surface that shows a provider.
//

import SwiftUI
import AgentUsageKit

// MARK: - Freshness

extension ProviderStatus {
    /// Neutral symbols for the freshness caption. Unlike `systemImage`, never a
    /// filled warning shape, because only pace is green, orange or red.
    var freshnessSymbol: String {
        switch self {
        case .fresh: "checkmark.circle"
        case .cached: "clock.arrow.circlepath"
        case .offline: "wifi.slash"
        case .rateLimited: "hourglass"
        case .serviceDown: "exclamationmark.icloud"
        case .tokenExpired: "pause.circle"
        case .renewingLogin: "arrow.triangle.2.circlepath"
        case .failed: "xmark.circle"
        }
    }

    /// Why the data is not fresh, without the age: "No internet connection."
    func reason(now: Date) -> String {
        detail(fetchedAt: nil, now: now)
    }
}

/// "Cached, updated 18m ago" under a provider's name: the status words and
/// symbol, secondary and without a severity colour.
struct ProviderFreshnessCaption: View {
    @Environment(\.secondaryText) private var secondaryText
    let status: ProviderStatus
    var fetchedAt: Date?
    var now: Date = Date()

    var body: some View {
        #if os(macOS)
        if status == .tokenExpired {
            VStack(alignment: .leading, spacing: 6) {
                caption
                Text(status.reason(now: now))
                    .font(.caption)
                    .foregroundStyle(secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                PausedClaudeActions()
                    .controlSize(.small)
            }
        } else {
            caption
        }
        #else
        caption
        #endif
    }

    private var caption: some View {
        // An HStack, not a Label, so a List row does not indent it as a row icon.
        HStack(spacing: 4) {
            Image(systemName: status.freshnessSymbol)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(secondaryText)
        .help(status.detail(fetchedAt: fetchedAt, now: now))
        .accessibilityElement(children: .combine)
        .accessibilityHint(status.detail(fetchedAt: fetchedAt, now: now))
    }

    private var text: String {
        guard let fetchedAt else { return status.title }
        return "\(status.title), updated \(DateFormatters.relativeDescription(from: fetchedAt, to: now))"
    }
}

#if os(macOS)
/// Ways to resume paused Claude limits: by hand, or by letting the app do it from now on.
struct PausedClaudeActions: View {
    private let renewal = ClaudeLoginRenewalService.shared

    var body: some View {
        HStack(spacing: 8) {
            CopyClaudeCommandButton()
            // On, but the script was deleted or an app update changed it.
            if !renewal.isEnabled || renewal.scriptState != .ready {
                Button(renewal.isEnabled ? "Set Up Again…" : "Keep Updated…") {
                    renewal.beginSetup()
                    NotificationCenter.default.post(name: .showSettings, object: SettingsPane.providers)
                }
                .help("Let \(Constants.appDisplayName) renew Claude Code’s login for you")
            }
        }
    }
}

/// Copies the command that renews Claude's token. A session renews the token, or asks
/// to log in if that lapsed too.
private struct CopyClaudeCommandButton: View {
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : "Copy Command") {
            NSPasteboard.general.clearContents()
            copied = NSPasteboard.general.setString("claude", forType: .string)
        }
        .help("Copy “claude” to paste in Terminal")
    }
}
#endif

// MARK: - Limit resets

/// Banked limit resets, above the limits they refill: how many, and when each one expires.
/// Not a button, because only the provider's own app can use a reset.
struct LimitResetsRow: View {
    /// Without expired ones, and at least one.
    let resets: RateLimitResetCredits
    /// Named to VoiceOver where rows of several providers share a screen.
    var provider: Provider?
    var now: Date = Date()
    /// Whether an expiry under 24 hours away says how long that is.
    var showsCountdown = false
    /// A sentence about the first expiry.
    var paceNote: String?

    var body: some View {
        let title = "\(resets.availableCount) limit \(resets.availableCount == 1 ? "reset" : "resets")"
        let expiries = Self.expiries(of: resets, now: now, showsCountdown: showsCountdown)
        HStack(spacing: 10) {
            // A ticket, not an arrow, which would look like a button that resets the limits.
            Image(systemName: "ticket.fill")
                .font(.title2)
                .foregroundStyle(cooldownEnd == nil ? AgentUsageColors.limitReset : .secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.headline)
                    .accessibilityLabel([provider?.displayName, title].compactMap(\.self).joined(separator: ", "))
                if let cooldownEnd {
                    Text("Usable from \(UsageWindow.resetClockLabel(for: cooldownEnd, now: now))")
                }
                ForEach(expiries, id: \.self) { expiry in
                    Text(expiry)
                    if let paceNote, expiry == expiries.first {
                        Text(paceNote).font(.subheadline)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        #if os(macOS)
        // A box of its own, because Mac forms ignore `listRowBackground`.
        .padding(10)
        .background(Self.tint, in: .rect(cornerRadius: 10))
        #else
        .listRowBackground(Color(.secondarySystemGroupedBackground).overlay(Self.tint))
        .listRowSeparator(.hidden, edges: .bottom)
        #endif
    }

    private static let tint = AgentUsageColors.limitReset.opacity(0.16)

    /// When a reset can next be used, while that is still ahead.
    private var cooldownEnd: Date? {
        resets.cooldownUntil.flatMap { $0 > now ? $0 : nil }
    }

    /// "Expires 15:59", or a line for each time when they differ: "2 expire Sat 09:00" and
    /// "1 expires 3 Jan". Never empty.
    nonisolated static func expiries(
        of resets: RateLimitResetCredits,
        now: Date,
        showsCountdown: Bool = false,
        locale: Locale = .current
    ) -> [String] {
        // Codex lists dates apart from the count, so there can be more of them.
        let dates = resets.expirations.sorted().prefix(resets.availableCount)
        var groups: [(clock: String, countdown: String, count: Int)] = []
        for date in dates {
            let clock = UsageWindow.resetClockLabel(for: date, now: now, locale: locale)
            if groups.last?.clock == clock {
                groups[groups.count - 1].count += 1
            } else {
                groups.append((clock, showsCountdown ? countdown(to: date, from: now, locale: locale) : "", 1))
            }
        }
        let undated = resets.availableCount - dates.count
        guard let first = groups.first else { return ["No expiry given"] }
        if groups.count == 1, undated == 0 {
            return ["\(first.count == 1 ? "Expires" : "Expire") \(first.clock)\(first.countdown)"]
        }
        return groups.map { "\($0.count) \($0.count == 1 ? "expires" : "expire") \($0.clock)\($0.countdown)" }
            + (undated > 0 ? ["\(undated) with no expiry given"] : [])
    }

    /// ", in 2 hr, 5 min" within a day of `date`, otherwise nothing.
    private nonisolated static func countdown(to date: Date, from now: Date, locale: Locale) -> String {
        let remaining = date.timeIntervalSince(now)
        guard remaining > 0, remaining < 24 * 60 * 60 else { return "" }
        guard remaining >= 60 else { return ", in under a minute" }
        let style = Date.ComponentsFormatStyle(style: .abbreviated, locale: locale, fields: [.hour, .minute])
        return ", in \((now..<date).formatted(style))"
    }
}

// MARK: - Extra usage

/// On-demand spend on top of the plan: dollars of the cap, a plum progress
/// view (spend, not pace), and what the cap is.
struct ExtraUsageRow: View {
    @Environment(\.secondaryText) private var secondaryText
    let extraUsage: ExtraUsageCost
    /// When the cap starts again, if the provider reports it. nil leaves the
    /// "Cap resets" sentence out rather than guessing a date.
    var capResetsAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Extra usage")
                    .font(.subheadline)
                Spacer()
                Text(valueText)
                    .font(.headline)
                    .monospacedDigit()
            }
            ProgressView(value: extraUsage.normalized) { Text("Extra usage") }
                .labelsHidden()
                .tint(AgentUsageColors.extraUsageAccent)
                .accessibilityHidden(true)
            Text(Self.caption(capResetsAt: capResetsAt))
                .font(.caption)
                .foregroundStyle(secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Extra usage")
        .accessibilityValue("\(valueText) used")
    }

    /// "$12.40 of $50".
    private var valueText: String {
        let used = FloatingPointFormatStyle<Double>.Currency(code: extraUsage.currencyCode).presentation(.narrow)
        let limit = used.precision(.fractionLength(0))
        return "\(extraUsage.used.formatted(used)) of \(extraUsage.limit.formatted(limit))"
    }

    /// "Billed after a limit is reached. Cap resets 1 Jan."
    nonisolated static func caption(capResetsAt: Date?) -> String {
        let billed = "Billed after a limit is reached."
        guard let capResetsAt else { return billed }
        return "\(billed) Cap resets \(capResetsAt.formatted(.dateTime.day().month(.abbreviated)))."
    }
}

extension ProviderUsageSnapshot {
    /// A limit is past 100% and what is used now is billed.
    nonisolated var isBillingExtraUsage: Bool {
        extraUsage != nil && windows.contains(where: \.isUsingExtraUsage)
    }

    /// When the extra-usage cap starts again: the end of the billing cycle for
    /// providers whose on-demand spend follows one. Claude reports no reset
    /// date for its monthly limit, so it gets nil.
    nonisolated var extraUsageCapResetsAt: Date? {
        switch provider {
        case .grok:
            windows.first { $0.windowID.rawValue == "grok.monthly" }?.resetsAt
        default:
            nil
        }
    }
}

#if DEBUG
#Preview("Status rows") {
    let now = Date()
    VStack(alignment: .leading, spacing: 16) {
        ForEach([
            ProviderStatus.cached, .offline, .rateLimited(until: now.addingTimeInterval(2_520)),
            .serviceDown, .tokenExpired, .renewingLogin, .failed(message: "Sign in again with the Grok CLI."),
        ], id: \.title) { status in
            ProviderFreshnessCaption(status: status, fetchedAt: now.addingTimeInterval(-1_080), now: now)
        }
        LimitResetsRow(
            resets: RateLimitResetCredits(
                availableCount: 3, expirations: [now.addingTimeInterval(18_000), now.addingTimeInterval(800_000)]
            ),
            now: now, showsCountdown: true,
            paceNote: "At this pace, you’ll have used about 50% when this expires."
        )
        LimitResetsRow(resets: RateLimitResetCredits(availableCount: 1), now: now)
        LimitResetsRow(
            resets: RateLimitResetCredits(
                availableCount: 1, expirations: [now.addingTimeInterval(200_000)], cooldownUntil: now.addingTimeInterval(9_000)
            ),
            now: now
        )
        ExtraUsageRow(
            extraUsage: ExtraUsageCost(used: 12.40, limit: 50, currencyCode: "USD"),
            capResetsAt: now.addingTimeInterval(1_900_000)
        )
    }
    .padding()
    .frame(width: 340)
}
#endif
