//
//  WidgetUsageComponents.swift
//  AgentUsageWidgets
//
//  Compact WidgetKit adaptations of the shared provider-card visual system.
//

import AgentUsageKit
import SwiftUI
import WidgetKit

/// Small widget text styles. The HIG asks for widget text of 11 points or
/// larger, but macOS renders caption, caption 2, and footnote at 10 points;
/// subheadline is the smallest macOS style that meets it. iOS keeps its own
/// styles, which are already 11 points or larger.
extension Font.TextStyle {
    static var widgetCaption2: Font.TextStyle {
        #if os(macOS)
        .subheadline
        #else
        .caption2
        #endif
    }

    static var widgetCaption: Font.TextStyle {
        #if os(macOS)
        .subheadline
        #else
        .caption
        #endif
    }

    static var widgetFootnote: Font.TextStyle {
        #if os(macOS)
        .subheadline
        #else
        .footnote
        #endif
    }
}

extension Font {
    static var widgetCaption2: Font { .system(.widgetCaption2) }
    static var widgetCaption: Font { .system(.widgetCaption) }
    static var widgetFootnote: Font { .system(.widgetFootnote) }
}

/// Brand wash for the system widget container. WidgetKit supplies the outer
/// shape and 16-point margins; this view must stay inside `containerBackground`
/// so StandBy and CarPlay can remove it.
struct WidgetProviderBackground: View {
    var body: some View {
        ZStack {
            Color(.systemBackground)
            AgentUsageColors.usageProgress.opacity(0.06)
        }
    }
}

/// Provider identity shared by every home-screen widget family.
struct WidgetProviderIdentity: View {
    let provider: AgentUsageKit.Provider
    var font: Font = .headline

    var body: some View {
        HStack(spacing: 5) {
            ProviderIcon(provider, size: 14)
                .foregroundStyle(AgentUsageColors.usageProgress)
                .widgetAccentable()
            Text(provider.displayName)
                .foregroundStyle(.primary)
        }
            .font(font)
            .fontWeight(.bold)
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(provider.displayName)
    }
}

/// Reset countdown for widget rows.
///
/// Only the final hour uses a system-updating `Text(timerInterval:countsDown:)`. Longer horizons use a
/// static phrase derived from the entry date: WidgetKit reserves the widest
/// possible width for `Text(_:style:)`, which starves neighbouring titles and
/// progress bars, and the timeline already re-renders every five minutes.
struct WidgetResetLabel: View {
    let usage: UsageWindow
    let now: Date
    var includePrefix: Bool = true

    var body: some View {
        Group {
            if usage.resetsAt <= now {
                Text(includePrefix ? "Resets now" : "now")
            } else if usage.resetsAt.timeIntervalSince(now) < 3600 {
                // A bounded countdown stops at 0:00; `style: .timer` would
                // count back up once `resetsAt` passes between entries.
                let countdown = Text(timerInterval: now...usage.resetsAt, countsDown: true)
                if includePrefix {
                    Text("Resets in ") + countdown
                } else {
                    countdown
                }
            } else if includePrefix {
                Text(usage.resetDescription(from: now))
            } else {
                Text(usage.timeUntilReset(from: now))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// A widget row's pace: the symbol, tint and words shared by every family.
/// Locked windows and windows past their reset are grey, never a pace colour,
/// matching `UsageRowView`.
struct WidgetPace {
    let symbol: String
    let tint: Color
    let words: String
    /// Locked or past its reset: draw an empty grey bar.
    let isNeutral: Bool

    init(usage: UsageWindow, now: Date) {
        if usage.lockedReason != nil {
            symbol = "lock.fill"
            tint = .secondary
            words = "Locked"
            isNeutral = true
        } else if let pace = usage.pace(at: now) {
            symbol = pace.symbol
            tint = pace.tint
            words = usage.paceLabel(at: now) ?? pace.label
            isNeutral = false
        } else {
            symbol = "arrow.trianglehead.2.clockwise"
            tint = .secondary
            words = "Waiting for update"
            isNeutral = true
        }
    }
}

/// The pace bar for widget rows. `PaceBarGaugeStyle` draws custom shapes, so
/// `.redacted` never touches it: blank it while a placeholder or privacy
/// redaction is active, and for neutral (locked or rolled-over) windows.
struct WidgetRedactablePaceBar: View {
    @Environment(\.redactionReasons) private var redactionReasons

    let usage: UsageWindow
    let now: Date

    var body: some View {
        if redactionReasons.isEmpty, !WidgetPace(usage: usage, now: now).isNeutral {
            PaceBar(usage: usage, now: now)
        } else {
            Gauge(value: 0) { Text("Usage") }
                .gaugeStyle(PaceBarGaugeStyle(elapsed: nil, tint: .secondary))
        }
    }
}

/// The widget-sized counterpart to `UsageRowView`: same title/reset hierarchy,
/// pace bar, rounded usage figure, and pace symbol and words.
struct WidgetUsageRow: View {
    let title: String
    let usage: UsageWindow
    let now: Date

    private var pace: WidgetPace {
        WidgetPace(usage: usage, now: now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.callout)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Spacer(minLength: 4)
                WidgetResetLabel(usage: usage, now: now)
                    .font(.widgetFootnote)
                    .foregroundStyle(.secondary)
            }

            WidgetRedactablePaceBar(usage: usage, now: now)
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(usage.percentUsed)%")
                    .font(.system(.callout, design: .rounded, weight: .bold))
                Text("used")
                    .font(.widgetFootnote)
                    .foregroundStyle(.secondary)

                if usage.isUsingExtraUsage {
                    Text("+\(usage.extraUsagePercent)% extra")
                        .font(.widgetFootnote)
                        .foregroundStyle(AgentUsageColors.extraUsageAccent)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Label {
                    Text(pace.words)
                } icon: {
                    Image(systemName: pace.symbol)
                        .foregroundStyle(pace.tint)
                }
                    .font(.widgetFootnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) usage")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(usage.resetDescription(from: now))
    }

    private var accessibilityValue: String {
        var parts = ["\(usage.percentUsed) percent used", pace.words]
        if usage.isUsingExtraUsage {
            parts.append("\(usage.extraUsagePercent) percent extra usage")
        }
        return parts.joined(separator: ", ")
    }
}

/// One provider's glance row for Medium and Large overview widgets.
struct WidgetProviderGlanceRow: View {
    enum Style {
        /// Medium density: provider · window, percent, pace symbol, bar, and compact reset.
        case compact
        /// Large density: provider identity plus the canonical usage row.
        case regular
    }

    let provider: AgentUsageKit.Provider
    let usage: UsageWindow
    let now: Date
    var style: Style = .compact

    private var pace: WidgetPace {
        WidgetPace(usage: usage, now: now)
    }

    var body: some View {
        switch style {
        case .compact:
            compactRow
        case .regular:
            regularRow
        }
    }

    private var compactRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                ProviderIcon(provider, size: 12)
                    .foregroundStyle(AgentUsageColors.usageProgress)
                    .widgetAccentable()
                Text(provider.displayName)
                    .fontWeight(.semibold)
                    .layoutPriority(1)
                    .lineLimit(1)
                Text("·")
                    .foregroundStyle(.secondary)
                Text(usage.displayName)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(usage.percentUsed)%")
                    .font(.system(.widgetCaption, design: .rounded, weight: .bold))
                    .layoutPriority(1)
                if usage.isUsingExtraUsage {
                    Text("+\(usage.extraUsagePercent)% extra")
                        .foregroundStyle(AgentUsageColors.extraUsageAccent)
                        .lineLimit(1)
                }
                Image(systemName: pace.symbol)
                    .foregroundStyle(pace.tint)
                    .accessibilityHidden(true)
            }
            .font(.widgetCaption)

            HStack(spacing: 8) {
                WidgetRedactablePaceBar(usage: usage, now: now)
                    .accessibilityHidden(true)
                WidgetResetLabel(usage: usage, now: now, includePrefix: false)
                    .font(.widgetCaption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(provider.displayName), \(usage.displayName) usage")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(usage.resetDescription(from: now))
    }

    private var regularRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                ProviderIcon(provider, size: 14)
                    .foregroundStyle(AgentUsageColors.usageProgress)
                    .widgetAccentable()
                Text(provider.displayName)
                    .font(.subheadline)
                    .fontWeight(.bold)
                    .layoutPriority(1)
                    .lineLimit(1)
                Text(usage.displayName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(usage.percentUsed)%")
                    .font(.system(.callout, design: .rounded, weight: .bold))
                    .layoutPriority(1)
            }

            WidgetRedactablePaceBar(usage: usage, now: now)
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                WidgetResetLabel(usage: usage, now: now)
                    .font(.widgetFootnote)
                    .foregroundStyle(.secondary)
                if usage.isUsingExtraUsage {
                    Text("+\(usage.extraUsagePercent)% extra")
                        .font(.widgetFootnote)
                        .foregroundStyle(AgentUsageColors.extraUsageAccent)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Label {
                    Text(pace.words)
                } icon: {
                    Image(systemName: pace.symbol)
                        .foregroundStyle(pace.tint)
                }
                    .font(.widgetFootnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(provider.displayName), \(usage.displayName) usage")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(usage.resetDescription(from: now))
    }

    private var accessibilityValue: String {
        var parts = ["\(usage.percentUsed) percent used", pace.words]
        if usage.isUsingExtraUsage {
            parts.append("\(usage.extraUsagePercent) percent extra usage")
        }
        return parts.joined(separator: ", ")
    }
}

/// One-line secondary window under a Large overview row: name, short bar, percent.
struct WidgetSecondaryWindowRow: View {
    let usage: UsageWindow
    let now: Date

    private var pace: WidgetPace {
        WidgetPace(usage: usage, now: now)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(usage.displayName)
                .font(.widgetFootnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            WidgetRedactablePaceBar(usage: usage, now: now)
                .frame(width: 72)
                .accessibilityHidden(true)
            Text("\(usage.percentUsed)%")
                .font(.system(.widgetFootnote, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .frame(minWidth: 36, alignment: .trailing)
            Image(systemName: pace.symbol)
                .font(.widgetFootnote)
                .foregroundStyle(pace.tint)
                .accessibilityHidden(true)
        }
        .padding(.leading, 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(usage.displayName) usage")
        .accessibilityValue("\(usage.percentUsed) percent used, \(pace.words)")
        .accessibilityHint(usage.resetDescription(from: now))
    }
}
