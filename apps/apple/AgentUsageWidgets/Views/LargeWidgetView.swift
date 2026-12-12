//
//  LargeWidgetView.swift
//  AgentUsageWidgets
//

import SwiftUI
import AgentUsageKit
import WidgetKit

/// Every provider as a group: the glance window first, then as many of the
/// provider's other windows as fit.
struct LargeWidgetView: View {
    @Environment(\.hidesUsageFigures) private var hidesUsageFigures

    /// The most further windows any layout tries; each extra one adds a
    /// candidate layout for `ViewThatFits`.
    private static let maxSecondaryWindows = 6

    let entry: WidgetEntry

    var body: some View {
        let glances = entry.glanceWindows
        if glances.isEmpty {
            WidgetNoDataView(reason: entry.unavailableReason, provider: entry.provider)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                header(glances)

                // Graded fallback: drop further windows one at a time, last
                // provider first, until the groups fit, rather than all at once.
                let budget = min(secondaryWindowCount(glances), Self.maxSecondaryWindows)
                ViewThatFits(in: .vertical) {
                    ForEach((0...budget).reversed(), id: \.self) { count in
                        providerList(glances, secondaryBudget: count)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    private func header(_ glances: [WidgetGlanceWindow]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Usage")
                .font(.headline)
            Spacer(minLength: 8)
            if hidesUsageFigures {
                // The corner badge takes the freshness label's place.
                WidgetProBadge()
            } else if let fetchedAt = glances.map(\.fetchedAt).max() {
                WidgetFreshnessLabel(entry: entry, fetchedAt: fetchedAt)
            }
        }
    }

    private func providerList(_ glances: [WidgetGlanceWindow], secondaryBudget: Int) -> some View {
        let groups = groups(glances, secondaryBudget: secondaryBudget)
        // Groups sit further apart than the rows inside a group.
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(groups, id: \.glance.id) { group in
                VStack(alignment: .leading, spacing: 8) {
                    let shown = [group.glance.window] + group.secondary
                    WidgetUsageRow(
                        provider: group.glance.provider,
                        usage: group.glance.window,
                        pace: entry.pace(
                            for: group.glance.window,
                            provider: group.glance.provider,
                            fetchedAt: group.glance.fetchedAt,
                            shown: shown
                        ),
                        now: entry.date
                    )
                    ForEach(group.secondary, id: \.windowID) { usage in
                        WidgetUsageRow(
                            provider: nil,
                            usage: usage,
                            pace: entry.pace(
                                for: usage,
                                provider: group.glance.provider,
                                fetchedAt: group.glance.fetchedAt,
                                shown: shown
                            ),
                            now: entry.date
                        )
                    }
                }
            }
        }
    }

    /// Each provider's further windows, handed out in provider order until
    /// `secondaryBudget` runs out.
    private func groups(
        _ glances: [WidgetGlanceWindow],
        secondaryBudget: Int
    ) -> [(glance: WidgetGlanceWindow, secondary: [UsageWindow])] {
        var remaining = secondaryBudget
        return glances.map { glance in
            let others = otherWindows(for: glance)
            let taken = Array(others.prefix(remaining))
            remaining -= taken.count
            return (glance, taken)
        }
    }

    private func secondaryWindowCount(_ glances: [WidgetGlanceWindow]) -> Int {
        glances.reduce(0) { $0 + otherWindows(for: $1).count }
    }

    /// The provider's live windows other than its glance window, in published order.
    private func otherWindows(for glance: WidgetGlanceWindow) -> [UsageWindow] {
        entry.liveWindows(for: glance.provider)
            .filter { $0.windowID != glance.window.windowID }
    }
}

#if DEBUG
#Preview("Large", as: .systemLarge) {
    AgentUsageWidgets()
} timeline: {
    WidgetEntry.previewOverview()
    WidgetEntry.preview(provider: .grok)
    WidgetEntry.previewMixedFreshness()
    WidgetEntry.previewBlocked()
    WidgetEntry.previewStale()
}

#Preview("Large — No data", as: .systemLarge) {
    AgentUsageWidgets()
} timeline: {
    WidgetEntry.previewNoData()
}
#endif
