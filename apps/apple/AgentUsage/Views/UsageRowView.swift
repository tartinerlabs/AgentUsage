//
//  UsageRowView.swift
//  AgentUsage
//

import SwiftUI
import AgentUsageKit

/// One rate window: its name and value, the pace bar with a marker for the time elapsed, then
/// the pace symbol and words with the reset time. One design for every overview and each
/// provider's page. Locked windows, windows waiting for an update after a reset, and expired
/// one-time allowances are neutral grey, never a pace colour.
struct UsageRowView: View {
    @Environment(\.secondaryText) private var secondaryText

    /// How much of the row shares a line. Each falls back to the next narrower one.
    enum Layout {
        /// Name, bar, value, pace and reset on one line, for the Mac window.
        case oneLine
        /// Name, bar and value, then pace and reset, for the popover.
        case twoLines
        /// Name and value, the bar, then pace and reset.
        case stacked
    }

    let title: String
    let usage: UsageWindow
    /// Named to VoiceOver where rows of several providers share a screen.
    var provider: Provider?
    var now: Date = Date()
    var showExtraUsage: Bool = true
    var isCurrent: Bool = true
    var layout = Layout.stacked
    /// Whether a reset under 24 hours away says how long that is.
    var showsCountdown = true

    var body: some View {
        Group {
            switch layout {
            case .oneLine:
                ViewThatFits(in: .horizontal) {
                    oneLine
                    twoLines
                    stacked
                }
            case .twoLines:
                ViewThatFits(in: .horizontal) {
                    twoLines
                    stacked
                }
            case .stacked:
                stacked
            }
        }
        // MARK: - Accessibility
        // Not `.combine`: the checkmark symbol would make every healthy limit "Selected".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
    }

    // MARK: - Layouts

    private var oneLine: some View {
        HStack(spacing: 14) {
            Text(title).fixedSize().frame(minWidth: 60, alignment: .leading)
            bar.frame(minWidth: 110)
            value.fixedSize().frame(minWidth: 42, alignment: .trailing)
            if isNeutral {
                // No reset time to line up, so the words take both columns.
                statusLabel.fixedSize().frame(minWidth: 362, alignment: .leading)
            } else {
                statusLabel.fixedSize().frame(minWidth: 178, alignment: .leading)
                // Fits "Use reset by Wed 10:44 AM", so 12-hour times keep the columns lined up.
                resetText.fixedSize().frame(minWidth: 170, alignment: .trailing)
            }
        }
    }

    /// The bar takes all the width a short name leaves in the popover, so a longer name does
    /// not fit and stacks, and every bar here starts at the same place.
    private var twoLines: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Text(title).fixedSize().frame(minWidth: 52, alignment: .leading)
                bar.frame(minWidth: 216)
                value.fixedSize().frame(minWidth: 38, alignment: .trailing)
            }
            statusLine
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                    Spacer()
                    value
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    value
                }
            }
            bar
            statusLine
        }
    }

    // MARK: - Parts

    private var value: some View {
        Text(valueText)
            .font(.headline)
            .monospacedDigit()
            .foregroundStyle(isNeutral ? secondaryText : .primary)
    }

    private var bar: some View {
        Group {
            if isNeutral {
                // An empty grey bar with no elapsed tick: the stored percentage
                // belongs to a period that has ended, or the window is locked.
                Gauge(value: 0) { Text(title) }
                    .gaugeStyle(AgentUsageKit.PaceBarGaugeStyle(elapsed: nil, tint: .secondary))
            } else {
                PaceBar(usage: usage, now: now, tint: isCurrent ? nil : .secondary)
                    .help(
                        usage.resetToUseBy(at: now) == nil
                            ? "The marker shows how much of the limit period has elapsed."
                            : "The marker shows how much of the time until your limit reset expires has elapsed."
                    )
            }
        }
        .accessibilityHidden(true) // The bar is decorative; the text carries it.
    }

    private var statusLine: some View {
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
        .foregroundStyle(secondaryText)
    }

    /// "Resets 4:52 pm", with the system countdown ("in 2 hr, 5 min") appended
    /// when the reset is under 24 hours away. Locked and waiting rows show none, and
    /// "Use reset by 3:59 pm" has none, because the box above the limits says it.
    @ViewBuilder
    private var resetText: some View {
        if !isNeutral {
            Group {
                if showsCountdown, usage.resetToUseBy(at: now) == nil, usage.showsResetCountdown(at: now) {
                    // Hours and minutes from the caller's clock, not the live
                    // `.relative` style, which ticks in seconds under an hour.
                    Text("\(resetClockText), in \((now..<max(now, usage.resetsAt)).formatted(.components(style: .abbreviated, fields: [.hour, .minute])))")
                } else {
                    Text(resetClockText)
                }
            }
            .foregroundStyle(secondaryText)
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

    /// "Runs out about 10:29", "Limit reached, +12% extra" past the plan limit, or the pace words.
    private var statusWords: String {
        let words = usage.runOutText(at: now, approximate: true) ?? usage.paceLabel(at: now) ?? ""
        return showsExtra ? "\(words), +\(usage.extraUsagePercent)% extra" : words
    }

    private var resetClockText: String {
        usage.deadlineClockText(at: now)
    }

    /// "82%", "$112 of $250" for a dollar budget, "–" while locked, waiting or expired.
    private var valueText: String {
        if isNeutral { return "–" }
        if let budget = usage.budget {
            return "\(budget.formattedUsed) of \(budget.formattedLimit)"
        }
        // Extra usage is said in the status words, so the value stops at the limit.
        return showsExtra ? "100%" : "\(usage.percentUsed)%"
    }

    // MARK: - Accessibility Helpers

    private var accessibilityLabel: String {
        [provider?.displayName, "\(title) usage"].compactMap(\.self).joined(separator: ", ")
    }

    var accessibilityValue: String {
        if isLocked { return "locked" }
        if hasRolledOver { return "\(resetClockText), waiting for update" }
        if hasExpired { return resetClockText }
        var parts = [usage.budget == nil ? "\(usage.percentUsed) percent used" : "\(valueText) used"]
        if !isCurrent { parts.append("last reported") }
        if let elapsed = usage.elapsedFraction(at: now) {
            parts.append("\(Int((elapsed * 100).rounded())) percent of the time elapsed")
        }
        if isCurrent { parts.append(statusWords) }
        parts.append(resetClockText)
        return parts.joined(separator: ", ")
    }
}

#Preview("Layouts") {
    let now = Date()
    func window(_ utilization: Double, resetIn: TimeInterval, _ type: UsageWindowType, lockedReason: String? = nil) -> UsageWindow {
        UsageWindow(utilization: utilization, resetsAt: now.addingTimeInterval(resetIn), windowType: type)
            .with(lockedReason: lockedReason)
    }
    let windows = [
        window(82, resetIn: 86_400 * 5, .opus),
        window(112, resetIn: 52 * 60, .session),
        window(12, resetIn: 86_400 * 3, .design),
        window(0, resetIn: 86_400 * 3, .fable, lockedReason: "not_in_plan"),
        window(60, resetIn: -600, .codexFiveHour),
    ]
    return VStack(alignment: .leading, spacing: 24) {
        VStack(spacing: 12) {
            ForEach(windows, id: \.windowID) { UsageRowView(title: $0.shortLimitName, usage: $0, now: now, layout: .twoLines, showsCountdown: false) }
        }
        .frame(width: 328)
        VStack(spacing: 12) {
            ForEach(windows, id: \.windowID) { UsageRowView(title: $0.shortLimitName, usage: $0, now: now, layout: .oneLine, showsCountdown: false) }
        }
        .frame(width: 640)
    }
    .padding()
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
