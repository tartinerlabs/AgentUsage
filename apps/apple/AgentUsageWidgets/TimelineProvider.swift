//
//  TimelineProvider.swift
//  AgentUsageWidgets
//

import AgentUsageKit
import Foundation
import WidgetKit

/// Shared timeline construction for the home-screen and lock-screen widgets.
enum WidgetTimelineLoader {
    private static let fetchTimeout: Duration = .seconds(8)
    private static let entryStride: TimeInterval = 5 * 60
    private static let reloadInterval: TimeInterval = 30 * 60
    private static let entryHorizon: TimeInterval = 35 * 60

    /// Prefer the complete Mac-published CloudKit payload, then fall back to the
    /// provider-neutral App Group cache. A modern provider-only record must not
    /// be combined with an older cached snapshot; limits the cache read later stay.
    static func currentSnapshots() async -> [ProviderUsageSnapshot] {
        // After Disconnect the app clears the cache; never fetch or re-save usage.
        guard !WidgetDataStorage.shared.isConnectionRevoked else { return [] }
        if let synced = await syncedPayload() {
            // The user can disconnect while the fetch is in flight.
            guard !WidgetDataStorage.shared.isConnectionRevoked else { return [] }
            let payload = synced.keepingNewerLimits(from: WidgetDataManager.load())
            WidgetDataStorage.shared.save(payload)
            return payload.providerSnapshots
        }
        return WidgetDataManager.load()
    }

    /// Cached usage, or in the widget gallery (`isPreview`) with nothing cached,
    /// a fabricated Claude sample so the gallery doesn't show "No usage data".
    /// Without Pro the gallery always shows the sample, so real usage never
    /// shows unblurred. Never used for a placed widget's timeline.
    static func previewSnapshots(
        isPreview: Bool,
        cached: [ProviderUsageSnapshot] = WidgetDataManager.load(),
        isLocked: Bool = isLocked,
        now: Date = .now
    ) -> [ProviderUsageSnapshot] {
        guard isPreview else { return cached }
        guard isLocked || cached.isEmpty else { return cached }
        return [gallerySample(now: now)]
    }

    static func gallerySample(now: Date) -> ProviderUsageSnapshot {
        ProviderUsageSnapshot(
            provider: .claude,
            windows: [
                UsageWindow(
                    utilization: 42,
                    resetsAt: now.addingTimeInterval(2.5 * 60 * 60),
                    windowType: .session
                ),
                UsageWindow(
                    utilization: 28,
                    resetsAt: now.addingTimeInterval(4 * 24 * 60 * 60),
                    windowType: .opus
                ),
            ],
            planName: "Max",
            fetchedAt: now
        )
    }

    /// Only the app writes the flag, after StoreKit confirms the purchase, and
    /// reloads every timeline when it changes.
    static var isLocked: Bool {
        !WidgetDataStorage.shared.isProUnlocked
    }

    /// The user's own usage, blurred by the views, or the labelled gallery
    /// sample while there is no live window to show.
    static func lockedEntry(
        snapshots: [ProviderUsageSnapshot],
        selection: UsageActivitySelection?,
        now: Date = .now
    ) -> WidgetEntry {
        let entry = WidgetEntry(date: now, snapshots: snapshots, selection: selection, isLocked: true)
        if entry.selectedWindow != nil { return entry }
        // The configured window is ignored because the sample only has Claude.
        return WidgetEntry(date: now, snapshots: [gallerySample(now: now)], isLocked: true, isSample: true)
    }

    static func lockedTimeline(
        snapshots: [ProviderUsageSnapshot],
        selection: UsageActivitySelection?,
        now: Date = .now
    ) -> Timeline<WidgetEntry> {
        let entry = lockedEntry(snapshots: snapshots, selection: selection, now: now)
        guard entry.isSample else {
            return timeline(snapshots: snapshots, selection: selection, from: now, isLocked: true)
        }
        // The app reloads when usage arrives or on purchase; the daily reload
        // is only a safety net.
        return Timeline(entries: [entry], policy: .after(now.addingTimeInterval(24 * 60 * 60)))
    }

    static func timeline(
        snapshots: [ProviderUsageSnapshot],
        selection: UsageActivitySelection?,
        from now: Date = .now,
        isLocked: Bool = false
    ) -> Timeline<WidgetEntry> {
        let entries = entryDates(snapshots: snapshots, from: now).map { date in
            WidgetEntry(
                date: date,
                snapshots: snapshots,
                selection: selection,
                isLocked: isLocked
            )
        }
        return Timeline(
            entries: entries,
            policy: .after(now.addingTimeInterval(reloadInterval))
        )
    }

    /// Entry dates: every `entryStride` through `entryHorizon`, plus the moments
    /// the presentation changes on its own. Each snapshot turns stale at
    /// `fetchedAt + WidgetEntry.staleThreshold`, even past the horizon, because
    /// WidgetKit keeps the last entry until it reloads, which can take hours.
    /// A live window that resets within the horizon gets an entry just after
    /// its reset. A banked reset that expires within a day gets one too, even past
    /// the horizon, so a late reload never says to use one that has gone. So does the
    /// moment a report of banked resets is a day old, and no longer counts.
    static func entryDates(snapshots: [ProviderUsageSnapshot], from now: Date) -> [Date] {
        var dates = stride(from: 0, through: entryHorizon, by: entryStride).map {
            now.addingTimeInterval($0)
        }
        let horizon = now.addingTimeInterval(entryHorizon)
        for snapshot in snapshots {
            let staleAt = snapshot.fetchedAt.addingTimeInterval(WidgetEntry.staleThreshold + 1)
            if staleAt > now {
                dates.append(staleAt)
            }
            for window in snapshot.liveWindows(now: now) where window.resetsAt <= horizon {
                // `isExpired` is strict, so step past the reset itself.
                dates.append(window.resetsAt.addingTimeInterval(1))
            }
            for expiry in snapshot.rateLimitResetCredits?.expirations ?? []
            where expiry > now && expiry.timeIntervalSince(now) < 24 * 60 * 60 {
                dates.append(expiry.addingTimeInterval(1))
            }
            if let reportEnds = snapshot.rateLimitResetCredits?.checkedAt?.addingTimeInterval(24 * 60 * 60),
               reportEnds > now {
                dates.append(reportEnds.addingTimeInterval(1))
            }
        }
        return Array(Set(dates)).sorted()
    }

    private static func syncedPayload() async -> WidgetUsagePayload? {
        await withTaskGroup(of: WidgetUsagePayload?.self) { group in
            group.addTask {
                guard let synced = await UsageSyncService.shared.fetchLatest() else { return nil }
                return WidgetUsagePayload(
                    snapshot: synced.snapshot,
                    providerSnapshots: synced.providerSnapshots
                )
            }
            group.addTask {
                try? await Task.sleep(for: fetchTimeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

struct HomeScreenTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry {
        WidgetEntry(date: .now, snapshots: WidgetTimelineLoader.previewSnapshots(isPreview: true))
    }

    func snapshot(for configuration: ConfigurationAppIntent, in context: Context) async -> WidgetEntry {
        // The gallery keeps its unlabelled sample, so people see what Pro shows.
        if !context.isPreview, WidgetTimelineLoader.isLocked {
            return WidgetTimelineLoader.lockedEntry(
                snapshots: WidgetDataManager.load(),
                selection: configuration.selection
            )
        }
        return WidgetEntry(
            date: .now,
            snapshots: WidgetTimelineLoader.previewSnapshots(isPreview: context.isPreview),
            selection: configuration.selection
        )
    }

    func timeline(for configuration: ConfigurationAppIntent, in context: Context) async -> Timeline<WidgetEntry> {
        let snapshots = await WidgetTimelineLoader.currentSnapshots()
        if WidgetTimelineLoader.isLocked {
            return WidgetTimelineLoader.lockedTimeline(
                snapshots: snapshots,
                selection: configuration.selection
            )
        }
        return WidgetTimelineLoader.timeline(
            snapshots: snapshots,
            selection: configuration.selection
        )
    }
}

struct LockScreenTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry {
        WidgetEntry(date: .now, snapshots: WidgetTimelineLoader.previewSnapshots(isPreview: true))
    }

    func snapshot(for configuration: ConfigurationAppIntent, in context: Context) async -> WidgetEntry {
        // The gallery keeps its unlabelled sample, so people see what Pro shows.
        if !context.isPreview, WidgetTimelineLoader.isLocked {
            return WidgetTimelineLoader.lockedEntry(
                snapshots: WidgetDataManager.load(),
                selection: configuration.selection
            )
        }
        return WidgetEntry(
            date: .now,
            snapshots: WidgetTimelineLoader.previewSnapshots(isPreview: context.isPreview),
            selection: configuration.selection
        )
    }

    func timeline(for configuration: ConfigurationAppIntent, in context: Context) async -> Timeline<WidgetEntry> {
        let snapshots = await WidgetTimelineLoader.currentSnapshots()
        if WidgetTimelineLoader.isLocked {
            return WidgetTimelineLoader.lockedTimeline(
                snapshots: snapshots,
                selection: configuration.selection
            )
        }
        return WidgetTimelineLoader.timeline(
            snapshots: snapshots,
            selection: configuration.selection
        )
    }
}
