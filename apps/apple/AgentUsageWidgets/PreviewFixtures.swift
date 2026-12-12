//
//  PreviewFixtures.swift
//  AgentUsageWidgets
//
//  DEBUG-only fabricated snapshots, so shipping widgets never present sample
//  values as real usage. The one Release sample is the widget-gallery preview
//  in `WidgetTimelineLoader.gallerySample(now:)` (TimelineProvider.swift).
//

#if DEBUG
import AgentUsageKit
import Foundation

extension ProviderUsageSnapshot {
    static var widgetPreviewSnapshots: [ProviderUsageSnapshot] {
        let now = Date()
        return [
            ProviderUsageSnapshot(
                provider: .claude,
                windows: [
                    UsageWindow(
                        utilization: 45,
                        resetsAt: now.addingTimeInterval(2.5 * 60 * 60),
                        windowType: .session
                    ),
                    UsageWindow(
                        utilization: 32,
                        resetsAt: now.addingTimeInterval(4 * 24 * 60 * 60),
                        windowType: .opus
                    ),
                    UsageWindow(
                        utilization: 28,
                        resetsAt: now.addingTimeInterval(5 * 24 * 60 * 60),
                        windowType: .sonnet
                    ),
                ],
                planName: "Max",
                fetchedAt: now
            ),
            ProviderUsageSnapshot(
                provider: .codex,
                windows: [
                    UsageWindow(
                        utilization: 72,
                        resetsAt: now.addingTimeInterval(90 * 60),
                        windowType: .codexFiveHour
                    ),
                    UsageWindow(
                        utilization: 38,
                        resetsAt: now.addingTimeInterval(5 * 24 * 60 * 60),
                        windowType: .codexWeekly
                    ),
                ],
                planName: "Plus",
                fetchedAt: now
            ),
            ProviderUsageSnapshot(
                provider: .cursor,
                windows: [
                    UsageWindow(
                        utilization: 92,
                        resetsAt: now.addingTimeInterval(12 * 24 * 60 * 60),
                        windowID: "cursor.total",
                        displayName: "Total usage",
                        totalDuration: 30 * 24 * 60 * 60
                    ),
                    UsageWindow(
                        utilization: 24,
                        resetsAt: now.addingTimeInterval(12 * 24 * 60 * 60),
                        windowID: "cursor.api",
                        displayName: "API usage",
                        totalDuration: 30 * 24 * 60 * 60
                    ),
                ],
                planName: "Pro",
                fetchedAt: now
            ),
            ProviderUsageSnapshot(
                provider: .grok,
                windows: [
                    UsageWindow(
                        utilization: 55,
                        resetsAt: now.addingTimeInterval(5 * 24 * 60 * 60 + 18 * 60 * 60),
                        windowType: .grokWeekly
                    ),
                ],
                planName: "SuperGrok",
                fetchedAt: now
            ),
        ]
    }
}

extension WidgetEntry {
    static func preview(provider: AgentUsageKit.Provider = .claude) -> WidgetEntry {
        let snapshots = ProviderUsageSnapshot.widgetPreviewSnapshots
        let window = snapshots.first(where: { $0.provider == provider })?.windows.first
        let selection = window.map {
            UsageActivitySelection(provider: provider, windowID: $0.windowID)
        }
        return WidgetEntry(date: .now, snapshots: snapshots, selection: selection)
    }

    /// Unconfigured widget: Medium/Large show every provider; Small resolves to
    /// the most urgent live window rather than Claude.
    static func previewOverview() -> WidgetEntry {
        WidgetEntry(date: .now, snapshots: ProviderUsageSnapshot.widgetPreviewSnapshots)
    }

    static func previewExtraUsage() -> WidgetEntry {
        let now = Date()
        let snapshot = ProviderUsageSnapshot(
            provider: .claude,
            windows: [
                UsageWindow(
                    utilization: 112,
                    resetsAt: now.addingTimeInterval(2.5 * 60 * 60),
                    windowType: .session
                )
            ],
            planName: "Max",
            fetchedAt: now
        )
        return WidgetEntry(
            date: now,
            snapshots: [snapshot],
            selection: UsageActivitySelection(provider: .claude, windowID: snapshot.windows[0].windowID)
        )
    }

    static func previewAtLimit() -> WidgetEntry {
        let now = Date()
        let snapshot = ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                UsageWindow(
                    utilization: 100,
                    resetsAt: now.addingTimeInterval(40 * 60),
                    windowType: .codexFiveHour
                )
            ],
            planName: "Plus",
            fetchedAt: now
        )
        return WidgetEntry(
            date: now,
            snapshots: [snapshot],
            selection: UsageActivitySelection(provider: .codex, windowID: snapshot.windows[0].windowID)
        )
    }

    static func previewStale() -> WidgetEntry {
        let now = Date()
        let snapshots = ProviderUsageSnapshot.widgetPreviewSnapshots.map { snapshot in
            ProviderUsageSnapshot(
                provider: snapshot.provider,
                windows: snapshot.windows,
                extraUsage: snapshot.extraUsage,
                planName: snapshot.planName,
                rateLimitResetCredits: snapshot.rateLimitResetCredits,
                effortSummaries: snapshot.effortSummaries,
                fetchedAt: now.addingTimeInterval(-60 * 60)
            )
        }
        let window = snapshots.first { $0.provider == .claude }?.windows.first
        let selection = window.map {
            UsageActivitySelection(provider: .claude, windowID: $0.windowID)
        }
        return WidgetEntry(date: now, snapshots: snapshots, selection: selection)
    }

    /// Claude's session has headroom, but the weekly window is at its limit:
    /// Small reads "Week limit reached" with "Back Thu 9:00".
    static func previewBlocked() -> WidgetEntry {
        let now = Date()
        let snapshot = ProviderUsageSnapshot(
            provider: .claude,
            windows: [
                UsageWindow(
                    utilization: 45,
                    resetsAt: now.addingTimeInterval(2.5 * 60 * 60),
                    windowType: .session
                ),
                UsageWindow(
                    utilization: 100,
                    resetsAt: now.addingTimeInterval(3 * 24 * 60 * 60),
                    windowType: .opus
                ),
            ],
            planName: "Max",
            fetchedAt: now
        )
        return WidgetEntry(
            date: now,
            snapshots: [snapshot],
            selection: UsageActivitySelection(provider: .claude, windowID: snapshot.windows[0].windowID)
        )
    }

    /// Fresh rows next to one provider (Cursor) whose fetch has been failing:
    /// only Cursor's row is dimmed and reads "As of".
    static func previewMixedFreshness() -> WidgetEntry {
        let now = Date()
        let snapshots = ProviderUsageSnapshot.widgetPreviewSnapshots.map { snapshot in
            guard snapshot.provider == .cursor else { return snapshot }
            return ProviderUsageSnapshot(
                provider: snapshot.provider,
                windows: snapshot.windows,
                extraUsage: snapshot.extraUsage,
                planName: snapshot.planName,
                rateLimitResetCredits: snapshot.rateLimitResetCredits,
                effortSummaries: snapshot.effortSummaries,
                fetchedAt: now.addingTimeInterval(-3 * 60 * 60)
            )
        }
        return WidgetEntry(date: now, snapshots: snapshots)
    }

    static func previewNoData(provider: AgentUsageKit.Provider? = nil) -> WidgetEntry {
        let selection = provider.map { selected -> UsageActivitySelection in
            let fallbackWindowID: UsageWindowID = switch selected {
            case .claude: "session"
            case .codex: "codexFiveHour"
            case .cursor: "cursor.total"
            case .openCode, .openCodeGo, .grok, .gemini, .antigravity: "custom"
            }
            return UsageActivitySelection(provider: selected, windowID: fallbackWindowID)
        }
        return WidgetEntry(
            date: .now,
            snapshots: [],
            selection: selection
        )
    }
}
#endif
