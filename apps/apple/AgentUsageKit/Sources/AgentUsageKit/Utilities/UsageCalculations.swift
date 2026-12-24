//
//  UsageCalculations.swift
//  AgentUsageKit
//
//  Shared usage calculation utilities to avoid duplication across services
//

import Foundation

/// Shared usage calculation utilities
public enum UsageCalculations {
    /// Compute the overall worst status across multiple usage windows
    /// - Parameter windows: Array of optional usage windows to evaluate
    /// - Parameter now: Reference date used for expiry and pace calculations
    /// - Returns: The worst status (critical > warning > onTrack), defaulting to onTrack if no windows
    public static func overallStatus(
        from windows: [UsageWindow?],
        asOf now: Date = Date()
    ) -> UsageStatus {
        let statuses = windows.compactMap { $0?.status(from: now) }

        // Return worst status: critical > warning > onTrack
        if statuses.contains(.critical) { return .critical }
        if statuses.contains(.warning) { return .warning }
        return .onTrack
    }

    /// Compute the overall worst status from a usage snapshot
    /// - Parameter snapshot: The usage snapshot to evaluate
    /// - Parameter now: Reference date used for expiry and pace calculations
    /// - Returns: The worst status across all windows
    public static func overallStatus(
        from snapshot: UsageSnapshot?,
        asOf now: Date = Date()
    ) -> UsageStatus {
        guard let snapshot else { return .onTrack }
        return overallStatus(
            from: [snapshot.session, snapshot.opus, snapshot.sonnet, snapshot.design, snapshot.fable],
            asOf: now
        )
    }

    /// Compute the overall worst status across Claude and every other monitored provider.
    ///
    /// Surfaces that present a single "how bad is it" indicator for the whole app must
    /// use this: reading Claude alone reports on-track while another provider is at 98%.
    public static func overallStatus(
        from snapshot: UsageSnapshot?,
        providerSnapshots: some Sequence<ProviderUsageSnapshot>,
        asOf now: Date = Date()
    ) -> UsageStatus {
        var windows: [UsageWindow?] = []
        if let snapshot {
            windows.append(contentsOf: [snapshot.session, snapshot.opus, snapshot.sonnet, snapshot.design, snapshot.fable])
        }
        for providerSnapshot in providerSnapshots where providerSnapshot.provider != .claude {
            windows.append(contentsOf: providerSnapshot.windows.map { $0 })
        }
        return overallStatus(from: windows, asOf: now)
    }
}

// MARK: - Verdict

/// The headline answer to "will my limits last until they reset?" across every
/// provider, picked by `UsageCalculations.verdict(for:asOf:)`.
public enum UsageVerdict: Sendable {
    /// No live window to judge: nothing fetched yet, or every window has reset.
    case noData
    /// Every live window lasts to its reset at the current pace.
    case allClear
    /// The live window whose allowance runs out first, and when.
    case runsOutEarly(provider: Provider, window: UsageWindow, runOut: Date)
    /// A live window at its limit or locked by the provider.
    case limitReached(provider: Provider, window: UsageWindow)

    /// The pace the verdict is led by; nil without data.
    public var pace: Pace? {
        switch self {
        case .noData: nil
        case .allClear: .onTrack
        case .runsOutEarly: .runsOutEarly
        case .limitReached: .limitReached
        }
    }
}

extension UsageCalculations {
    /// Picks the verdict from every provider's live windows.
    ///
    /// One-time credits count as live but are never ranked.
    /// A reached limit outranks everything; among several, the plan's own come before
    /// a single model's, then the one that resets last wins, since it blocks longest.
    /// Otherwise the earliest projected
    /// run-out wins. Canonical `Provider` order, then the snapshot's window order,
    /// breaks ties. Deliberately not `UsageActivitySelection.mostUrgent`, which
    /// ranks by the threshold-based `UsageStatus`.
    public static func verdict(
        for snapshots: [ProviderUsageSnapshot],
        asOf now: Date = Date()
    ) -> UsageVerdict {
        let ordered = snapshots.sorted { $0.provider.sortIndex < $1.provider.sortIndex }
        var hasLiveWindow = false
        var limit: (provider: Provider, window: UsageWindow)?
        var earliest: (provider: Provider, window: UsageWindow, runOut: Date)?

        for snapshot in ordered {
            for window in snapshot.liveWindows(now: now) {
                hasLiveWindow = true
                // A one-time credit running dry blocks nothing and never runs out
                // early; ranking it would pin the headline red until it expires.
                guard !window.isOneTime else { continue }
                switch window.pace(at: now) {
                case .limitReached:
                    let isPlans = window.sideLimitName == nil
                    let limitIsPlans = limit.map { $0.window.sideLimitName == nil } ?? false
                    if isPlans == limitIsPlans
                        ? window.resetsAt > (limit?.window.resetsAt ?? .distantPast)
                        : isPlans || limit == nil {
                        limit = (snapshot.provider, window)
                    }
                case .runsOutEarly:
                    guard let runOut = window.projectedRunOut(at: now) else { continue }
                    if runOut < (earliest?.runOut ?? .distantFuture) {
                        earliest = (snapshot.provider, window, runOut)
                    }
                case .onTrack, nil:
                    continue
                }
            }
        }

        if let limit { return .limitReached(provider: limit.provider, window: limit.window) }
        if let earliest {
            return .runsOutEarly(provider: earliest.provider, window: earliest.window, runOut: earliest.runOut)
        }
        return hasLiveWindow ? .allClear : .noData
    }

    /// The live window a one-line provider summary shows: the most severe pace
    /// (limit reached, then runs out early, then on track), then the highest
    /// utilization, then the sooner reset. One-time credits rank below every
    /// recurring window. nil when no window is live.
    public static func tightestWindow(
        in snapshot: ProviderUsageSnapshot,
        asOf now: Date = Date()
    ) -> UsageWindow? {
        snapshot.liveWindows(now: now).max { lhs, rhs in
            if lhs.isOneTime != rhs.isOneTime { return lhs.isOneTime }
            let lhsSeverity = paceSeverity(lhs.pace(at: now))
            let rhsSeverity = paceSeverity(rhs.pace(at: now))
            if lhsSeverity != rhsSeverity { return lhsSeverity < rhsSeverity }
            if lhs.utilization != rhs.utilization { return lhs.utilization < rhs.utilization }
            return lhs.resetsAt > rhs.resetsAt
        }
    }

    private static func paceSeverity(_ pace: Pace?) -> Int {
        switch pace {
        case .limitReached: 3
        case .runsOutEarly: 2
        case .onTrack: 1
        case nil: 0
        }
    }
}
