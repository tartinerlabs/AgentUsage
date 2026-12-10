//
//  LockScreenWidgetView.swift
//  AgentUsageWidgets
//

import SwiftUI
import AgentUsageKit
import WidgetKit

struct LockScreenWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: WidgetEntry

    var body: some View {
        if let usage = entry.selectedWindow {
            content(for: usage)
        } else {
            // WidgetNoDataView switches on the same family, so each accessory
            // shape gets its own empty treatment.
            WidgetNoDataView(reason: entry.unavailableReason, provider: entry.provider)
        }
    }

    @ViewBuilder
    private func content(for usage: UsageWindow) -> some View {
        switch family {
        case .accessoryCircular:
            circularView(for: usage)
        case .accessoryRectangular:
            rectangularView(for: usage)
        case .accessoryInline:
            inlineView(for: usage)
        default:
            circularView(for: usage)
        }
    }

    // MARK: - Circular

    private func circularView(for usage: UsageWindow) -> some View {
        let pace = WidgetPace(usage: usage, now: entry.date)
        let provider = entry.provider

        return Gauge(value: usage.normalized) {
            Group {
                if let provider {
                    ProviderIcon(provider, size: 10)
                } else {
                    Image(systemName: "chart.bar.xaxis")
                }
            }
            .font(.caption2)
        } currentValueLabel: {
            VStack(spacing: 0) {
                Text("\(usage.percentUsed)")
                    .font(.system(.body, design: .rounded, weight: .bold))
                Image(systemName: pace.symbol)
                    .font(.system(size: 7, weight: .semibold))
            }
        }
        .gaugeStyle(.accessoryCircular)
        .tint(pace.tint)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: usage, provider: provider))
        .accessibilityValue(accessibilityValue(for: usage, pace: pace))
        .accessibilityHint(accessibilityHint(for: usage))
    }

    // MARK: - Rectangular (Bar with text)

    private func rectangularView(for usage: UsageWindow) -> some View {
        // Derived from the entry's date, not `Date()` — WidgetKit renders every
        // entry of a timeline up front.
        let pace = WidgetPace(usage: usage, now: entry.date)
        let resetText = usage.resetDescription(from: entry.date)
        let provider = entry.provider

        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if let provider {
                    Label(provider)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                }
                Text(usage.displayName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if entry.isStale {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.caption2)
                }
                Spacer(minLength: 4)
                Text("\(usage.percentUsed)%")
                    .font(.system(.headline, design: .rounded, weight: .bold))
            }

            Gauge(value: usage.normalized) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinear)
            .tint(pace.tint)

            // Pace words come first; the reset text drops out when both do not fit.
            // It stays in the accessibility hint.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    rectangularPaceLabel(pace: pace, usage: usage)
                    Spacer(minLength: 4)
                    Text(entry.isStale ? "Updated \(entry.lastUpdatedDescription)" : resetText)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    rectangularPaceLabel(pace: pace, usage: usage)
                    Spacer(minLength: 0)
                }
                Label(pace.words, systemImage: pace.symbol)
                    .foregroundStyle(pace.tint)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption2)
            .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: usage, provider: provider))
        .accessibilityValue(accessibilityValue(for: usage, pace: pace))
        .accessibilityHint(accessibilityHint(for: usage))
    }

    @ViewBuilder
    private func rectangularPaceLabel(pace: WidgetPace, usage: UsageWindow) -> some View {
        Label(pace.words, systemImage: pace.symbol)
            .foregroundStyle(pace.tint)
            .fixedSize()
        if usage.isUsingExtraUsage {
            Text("+\(usage.extraUsagePercent)% extra")
                .foregroundStyle(AgentUsageColors.extraUsageAccent)
                .fixedSize()
        }
    }

    // MARK: - Inline (Single line text)

    private func inlineView(for usage: UsageWindow) -> some View {
        let pace = WidgetPace(usage: usage, now: entry.date)
        let provider = entry.provider

        return Group {
            if let provider {
                Text("\(provider.markImage) \(provider.displayName) \(usage.percentUsed)% \(Image(systemName: pace.symbol))")
            } else {
                Text("\(usage.percentUsed)% \(Image(systemName: pace.symbol))")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: usage, provider: provider))
        .accessibilityValue(accessibilityValue(for: usage, pace: pace))
        .accessibilityHint(accessibilityHint(for: usage))
    }

    private func accessibilityLabel(for usage: UsageWindow, provider: AgentUsageKit.Provider?) -> String {
        if let provider {
            return "\(provider.displayName), \(usage.displayName) usage"
        }
        return "\(usage.displayName) usage"
    }

    private func accessibilityValue(for usage: UsageWindow, pace: WidgetPace) -> String {
        var parts = ["\(usage.percentUsed) percent used", pace.words]
        if usage.isUsingExtraUsage {
            parts.append("\(usage.extraUsagePercent) percent extra usage")
        }
        if entry.isStale {
            parts.append("stale")
        }
        return parts.joined(separator: ", ")
    }

    private func accessibilityHint(for usage: UsageWindow) -> String {
        let freshness = "Updated \(entry.lastUpdatedDescription)"
        return "\(usage.resetDescription(from: entry.date)). \(freshness)"
    }
}

#if DEBUG
#Preview("Circular", as: .accessoryCircular) {
    AgentUsageLockScreenWidget()
} timeline: {
    WidgetEntry.previewOverview()
    WidgetEntry.preview(provider: .codex)
    WidgetEntry.previewNoData()
}

#Preview("Rectangular", as: .accessoryRectangular) {
    AgentUsageLockScreenWidget()
} timeline: {
    WidgetEntry.previewOverview()
    WidgetEntry.previewNoData()
}

#Preview("Inline", as: .accessoryInline) {
    AgentUsageLockScreenWidget()
} timeline: {
    WidgetEntry.previewOverview()
    WidgetEntry.previewNoData()
}
#endif
