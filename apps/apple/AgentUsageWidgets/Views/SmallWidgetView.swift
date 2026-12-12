//
//  SmallWidgetView.swift
//  AgentUsageWidgets
//

import SwiftUI
import AgentUsageKit
import WidgetKit

/// One window at a glance: provider and window name, the percent as the hero,
/// the pace bar, then the status and reset lines pinned to the bottom.
struct SmallWidgetView: View {
    let entry: WidgetEntry

    var body: some View {
        if let usage = entry.selectedWindow, let provider = entry.provider {
            content(for: usage, provider: provider)
        } else {
            WidgetNoDataView(reason: entry.unavailableReason, provider: entry.provider)
        }
    }

    private func content(for usage: UsageWindow, provider: AgentUsageKit.Provider) -> some View {
        // Time-dependent values are derived from the entry's date, not `Date()`:
        // WidgetKit renders every entry of a timeline up front.
        let pace = entry.selectedPace(for: usage)

        return VStack(alignment: .leading, spacing: 0) {
            WidgetProviderIdentity(provider: provider, font: .widgetFootnote)
            Text(usage.limitName)
                .font(.widgetCaption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)

            WidgetPercentText(usage: usage, style: .largeTitle, dims: pace.dims)
                .padding(.top, 2)

            WidgetRedactablePaceBar(usage: usage, now: entry.date, isStale: pace.kind == .stale)
                .padding(.top, 6)

            Spacer(minLength: 4)

            WidgetStatusLabel(pace: pace)
                .font(.widgetCaption)
            Text(pace.resetWords)
                .font(.widgetCaption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .usageFigure()
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WidgetPace.accessibilityLabel(provider: provider, usage: usage))
        .accessibilityValue(pace.accessibilityValue(for: usage))
        .accessibilityHint("\(pace.resetWords). From your Mac, \(entry.lastUpdatedDescription)")
    }
}

#if DEBUG
#Preview("Small", as: .systemSmall) {
    AgentUsageWidgets()
} timeline: {
    WidgetEntry.previewOverview()
    WidgetEntry.preview(provider: .claude)
    WidgetEntry.preview(provider: .codex)
    WidgetEntry.preview(provider: .grok)
}

#Preview("Small — States", as: .systemSmall) {
    AgentUsageWidgets()
} timeline: {
    WidgetEntry.preview(provider: .grok)
    WidgetEntry.previewStale()
    WidgetEntry.previewBlocked()
    WidgetEntry.previewAtLimit()
    WidgetEntry.previewExtraUsage()
}

#Preview("Small — No data", as: .systemSmall) {
    AgentUsageWidgets()
} timeline: {
    WidgetEntry.previewNoData()
}
#endif
