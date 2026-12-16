//
//  UsageRowView.swift
//  AgentUsage
//

import SwiftUI
import AgentUsageKit

/// One rate window: the name and value, the pace bar, then the pace symbol and
/// words with the reset time. Locked windows, windows waiting for an update
/// after a reset, and expired one-time allowances are neutral grey, never a pace
/// colour.
struct UsageRowView: View {
    let title: String
    let usage: UsageWindow
    var now: Date = Date()
    var showExtraUsage: Bool = true
    var isCurrent: Bool = true
    #if os(macOS)
    var showsElapsedRegion = true
    #else
    private let showsElapsedRegion = false
    #endif
    /// No longer drawn: the pace symbol in the status line replaces the dot.
    /// Kept only because the redesign spec previews still pass it.
    var showStatusDot: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline)
                Spacer()
                if let valueText {
                    Text(valueText)
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(isNeutral ? .secondary : .primary)
                }
            }

            Group {
                if isNeutral {
                    // An empty grey bar with no elapsed tick: the stored percentage
                    // belongs to a period that has ended, or the window is locked.
                    Gauge(value: 0) { Text(title) }
                        .gaugeStyle(AgentUsageKit.PaceBarGaugeStyle(elapsed: nil, tint: .secondary))
                } else {
                    PaceBar(
                        usage: usage,
                        now: now,
                        tint: isCurrent ? nil : .secondary,
                        showsElapsedRegion: showsElapsedRegion
                    )
                    .help("The marker shows how much of the limit period has elapsed.")
                }
            }
            .accessibilityHidden(true) // The bar is decorative; the text carries it.

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    statusLabel
                    Spacer()
                    resetText
                }
                .lineLimit(1)
                VStack(alignment: .leading, spacing: 2) {
                    statusLabel
                    resetText
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        // MARK: - Accessibility
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(resetClockText)
    }

    // MARK: - Status line

    private var statusLabel: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if isLocked {
                Image(systemName: "lock.fill")
                Text("Locked")
            } else if hasRolledOver {
                // Not clock.arrow.circlepath: that symbol means "Cached".
                Image(systemName: "arrow.trianglehead.2.clockwise")
                Text("\(resetClockText), waiting for update")
            } else if hasExpired {
                Text(resetClockText) // "Expired at 4:52 pm"
            } else if let pace {
                Image(systemName: pace.symbol)
                    .foregroundStyle(pace.tint)
                Text(statusWords)
            }
        }
    }

    /// "Resets 4:52 pm", with the system countdown ("in 2 hr, 5 min") appended
    /// when the reset is under 24 hours away. Locked and waiting rows show none.
    @ViewBuilder
    private var resetText: some View {
        if !isNeutral {
            if usage.showsResetCountdown(at: now) {
                // Hours and minutes from the caller's clock, not the live
                // `.relative` style, which ticks in seconds under an hour.
                Text("\(resetClockText), in \((now..<max(now, usage.resetsAt)).formatted(.components(style: .abbreviated, fields: [.hour, .minute])))")
            } else {
                Text(resetClockText)
            }
        }
    }

    // MARK: - Derived state

    /// The window reset after the shown data was fetched; its percentage is stale.
    private var hasRolledOver: Bool {
        usage.hasRolledOver(from: now)
    }

    /// A one-time allowance past its expiry: gone, so it has no pace.
    private var hasExpired: Bool {
        usage.isOneTime && usage.isExpired(from: now)
    }

    private var isLocked: Bool {
        usage.lockedReason != nil
    }

    /// Locked, waiting for an update, or expired: grey, with no pace.
    private var isNeutral: Bool {
        isLocked || hasRolledOver || hasExpired
    }

    private var pace: AgentUsageKit.Pace? {
        isCurrent ? usage.pace(at: now) : nil
    }

    private var showsExtra: Bool {
        showExtraUsage && usage.isUsingExtraUsage
    }

    /// "Limit reached, +12% extra" past the plan limit; otherwise the pace words.
    private var statusWords: String {
        let words = usage.paceLabel(at: now) ?? ""
        return showsExtra ? "\(words), +\(usage.extraUsagePercent)% extra" : words
    }

    private var resetClockText: String {
        usage.resetClockText(at: now)
    }

    /// "82%", "$112 of $250" for a dollar budget, "–" while waiting, nil when locked.
    private var valueText: String? {
        if isLocked { return nil }
        if hasRolledOver || hasExpired { return "–" }
        if let budget = usage.budget {
            return "\(budget.formattedUsed) of \(budget.formattedLimit)"
        }
        // Extra usage is said in the status words, so the value stops at the limit.
        return showsExtra ? "100%" : "\(usage.percentUsed)%"
    }

    // MARK: - Accessibility Helpers

    private var accessibilityLabel: String {
        "\(title) usage"
    }

    private var accessibilityValue: String {
        if isLocked { return "locked" }
        if hasRolledOver { return "waiting for update" }
        if hasExpired { return "expired" }
        var parts = [usage.budget == nil ? "\(usage.percentUsed) percent used" : "\(valueText ?? "") used"]
        if !isCurrent { parts.append("last reported") }
        if let elapsed = usage.elapsedFraction(at: now) {
            parts.append("\(Int((elapsed * 100).rounded())) percent of the time elapsed")
        }
        if showsExtra {
            parts.append("\(usage.extraUsagePercent) percent extra usage")
        }
        if isCurrent, let words = usage.paceLabel(at: now) {
            parts.append(words)
        }
        return parts.joined(separator: ", ")
    }
}

#Preview {
    let now = Date()
    func window(_ utilization: Double, resetIn: TimeInterval, _ type: UsageWindowType, lockedReason: String? = nil) -> UsageWindow {
        UsageWindow(
            utilization: utilization,
            resetsAt: now.addingTimeInterval(resetIn),
            windowType: type
        ).with(lockedReason: lockedReason)
    }

    return VStack(spacing: 20) {
        UsageRowView(title: "Session", usage: window(82, resetIn: 2 * 3600 + 5 * 60, .session), now: now)
        UsageRowView(title: "Session", usage: window(3, resetIn: 4 * 3600 + 42 * 60, .session), now: now)
        UsageRowView(title: "Week, all models", usage: window(44, resetIn: 86400 * 3, .opus), now: now)
        UsageRowView(title: "Session", usage: window(112, resetIn: 52 * 60, .session), now: now)
        UsageRowView(title: "Week, Opus", usage: window(0, resetIn: 86400 * 3, .opus, lockedReason: "not_in_plan"), now: now)
        UsageRowView(title: "Session", usage: window(60, resetIn: -600, .session), now: now)
        UsageRowView(
            title: "Plan spend",
            usage: window(44.8, resetIn: 86400 * 18, .opus)
                .with(budget: ExtraUsageCost(used: 112, limit: 250, currencyCode: "USD")),
            now: now
        )
    }
    .padding()
    .frame(width: 340)
}
