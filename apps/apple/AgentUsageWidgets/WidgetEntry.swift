//
//  WidgetEntry.swift
//  AgentUsageWidgets
//

import AgentUsageKit
import Foundation
import WidgetKit

struct WidgetEntry: TimelineEntry {
    let date: Date
    let snapshots: [ProviderUsageSnapshot]
    let provider: AgentUsageKit.Provider?
    let providerSnapshot: ProviderUsageSnapshot?
    let selection: UsageActivitySelection?
    /// Whether the user picked a window, rather than the widget following the
    /// most urgent one. Only a picked window pins its provider first.
    let isConfigured: Bool
    /// AgentUsage Pro is locked: the views blur the usage and link to the
    /// paywall.
    let isLocked: Bool
    /// The entry carries the gallery sample, not the user's usage. A locked
    /// widget shows it labelled, unblurred, until the Mac has published usage.
    let isSample: Bool

    /// How old a snapshot may be before the widget flags it.
    static let staleThreshold: TimeInterval = 45 * 60

    init(
        date: Date,
        snapshots: [ProviderUsageSnapshot],
        selection: UsageActivitySelection? = nil,
        isLocked: Bool = false,
        isSample: Bool = false
    ) {
        self.date = date
        self.isLocked = isLocked
        self.isSample = isSample
        self.snapshots = snapshots
        let resolvedSelection = selection
            ?? UsageActivitySelection.mostUrgent(in: snapshots, now: date)
        self.selection = resolvedSelection
        isConfigured = selection != nil
        provider = resolvedSelection?.provider
        providerSnapshot = resolvedSelection.flatMap { resolved in
            snapshots.first { $0.provider == resolved.provider }
        }
    }

    var selectedWindow: UsageWindow? {
        guard let providerSnapshot, let selection else { return nil }
        guard let window = providerSnapshot.windows.first(where: { $0.windowID == selection.windowID }),
              !window.isExpired(from: date) else {
            return nil
        }
        return window
    }

    /// Non-expired windows for a specific provider, in published order.
    func liveWindows(for provider: AgentUsageKit.Provider?) -> [UsageWindow] {
        guard let provider else { return [] }
        return snapshots.first { $0.provider == provider }?.liveWindows(now: date) ?? []
    }

    /// One live window per provider with quota data, most recently used first.
    /// A configured provider is pinned first; the rest keep their order.
    var glanceWindows: [WidgetGlanceWindow] {
        var glances = UsageActivitySelection.glanceWindows(
            in: snapshots,
            preferring: selection,
            now: date
        )
        if isConfigured, let provider = selection?.provider,
           let index = glances.firstIndex(where: { $0.provider == provider }) {
            glances.insert(glances.remove(at: index), at: 0)
        }
        return glances
    }

    /// Another live window of `provider` that stops work while `window` still
    /// has headroom: at its limit (or locked) and not on paid extra usage.
    func blockingWindow(for window: UsageWindow, provider: AgentUsageKit.Provider?) -> UsageWindow? {
        WidgetPace.blockingWindow(among: liveWindows(for: provider), excluding: window, now: date)
    }

    /// The glance status for `window` as of this entry: stale when its
    /// snapshot is, and "<Week> limit reached" when another window of the same
    /// provider blocks work and is not already on screen (`shown`).
    func pace(
        for window: UsageWindow,
        provider: AgentUsageKit.Provider?,
        fetchedAt: Date?,
        shown: [UsageWindow] = []
    ) -> WidgetPace {
        let pace = WidgetPace(
            usage: window,
            now: date,
            isStale: isStale(fetchedAt: fetchedAt),
            fetchedAt: fetchedAt
        )
        guard [.lasts, .noForecast, .runsOut].contains(pace.kind),
              let blocker = blockingWindow(for: window, provider: provider),
              !shown.contains(where: { $0.id == blocker.id }) else {
            return pace
        }
        return .blocked(by: blocker, base: pace, now: date)
    }

    /// The selected window's status, for Small and the Lock Screen.
    func selectedPace(for window: UsageWindow) -> WidgetPace {
        pace(for: window, provider: provider, fetchedAt: providerSnapshot?.fetchedAt)
    }

    /// Why a selected or summary presentation has no trustworthy value.
    var unavailableReason: WidgetUnavailableReason {
        if let selection {
            guard let providerSnapshot else { return .noData }
            guard let configuredWindow = providerSnapshot.windows.first(where: { $0.windowID == selection.windowID }) else {
                return providerSnapshot.windows.isEmpty ? .noData : .windowUnavailable
            }
            return configuredWindow.isExpired(from: date) ? .awaitingRefresh : .noData
        }

        let hasExpiredWindow = snapshots.contains { snapshot in
            snapshot.windows.contains { $0.isExpired(from: date) }
        }
        return hasExpiredWindow ? .awaitingRefresh : .noData
    }

    var lastUpdatedDescription: String {
        lastUpdatedDescription(for: providerSnapshot?.fetchedAt)
    }

    var isStale: Bool {
        isStale(fetchedAt: providerSnapshot?.fetchedAt)
    }

    /// The one freshness phrase: "just now", "2 min. ago" while fresh, and the
    /// absolute "as of 2:10 pm" once stale, so it never reads as recent.
    func lastUpdatedDescription(for fetchedAt: Date?) -> String {
        guard let fetchedAt else { return "never" }
        if isStale(fetchedAt: fetchedAt) {
            return "as of \(fetchedAt.formatted(date: .omitted, time: .shortened))"
        }
        if date.timeIntervalSince(fetchedAt) < 60 { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: fetchedAt, relativeTo: date)
    }

    func isStale(fetchedAt: Date?) -> Bool {
        guard let fetchedAt else { return false }
        return date.timeIntervalSince(fetchedAt) > Self.staleThreshold
    }
}

enum WidgetUnavailableReason {
    case noData
    case windowUnavailable
    case awaitingRefresh
}
