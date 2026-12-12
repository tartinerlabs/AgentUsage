//
//  AdaptiveRefreshPolicy.swift
//  AgentUsage
//
//  Chooses the next refresh delay for the Adaptive interval
//

import Foundation

/// What the Adaptive interval knows after a refresh: each live rate window's
/// utilisation, plus a time no fetch may happen before (every quota provider
/// is in a 429 cooldown).
nonisolated struct AdaptiveRefreshInputs: Sendable, Equatable {
    struct Window: Sendable, Equatable {
        /// Stable across refreshes, e.g. "claude/five_hour".
        let key: String
        /// Percentage, 0-100 (may exceed 100 in extra usage).
        let utilization: Double
        /// `nil` when the provider reports no reset time.
        let resetsAt: Date?
        /// When the provider reported this value. A cached window kept through a
        /// skipped or failed fetch keeps its old date, so it is not a new sample.
        let fetchedAt: Date
    }

    var windows: [Window] = []
    var notBefore: Date?
}

/// Schedules the next refresh for when usage is expected to have moved by an
/// amount worth showing.
///
/// Each window keeps a smoothed velocity in percentage points per second. A
/// moving window is due again once it has probably moved by a step that shrinks
/// as headroom runs out and never jumps an alert threshold. With nothing moving,
/// the delay backs off exponentially. The result is clamped, stretched in Low
/// Power Mode, pulled in to land just after a window resets, and held past any
/// rate-limit cooldown.
nonisolated struct AdaptiveRefreshPolicy: Sendable {
    static let minimumDelay: TimeInterval = 120
    static let maximumDelay: TimeInterval = 900
    static let baseDelay: TimeInterval = 300
    static let backoffFactor = 1.5
    /// Weight of the newest sample in the velocity average.
    static let smoothing = 0.5
    static let lowPowerFactor = 3.0
    /// Below this (0.02 pp per minute) a window counts as idle.
    static let movingVelocity = 0.02 / 60
    static let maximumStep = 5.0
    static let minimumStep = 1.0
    static let thresholds: [Double] = [50, 75, 90, 100]
    /// Fire this long after a reset so the provider has rolled the window over.
    static let resetGrace: TimeInterval = 30

    private struct Track: Sendable {
        var utilization: Double
        var resetsAt: Date?
        var observedAt: Date
        /// Percentage points per second; never negative.
        var velocity: Double?
    }

    private var tracks: [String: Track] = [:]
    /// Refreshes in a row where no window moved.
    private(set) var idleStreak = 0

    /// Fold a refresh's windows into each window's velocity.
    mutating func record(_ windows: [AdaptiveRefreshInputs.Window]) {
        var moved = false
        var measured = false
        var next: [String: Track] = [:]
        for window in windows {
            guard var track = tracks[window.key] else {
                next[window.key] = Track(utilization: window.utilization, resetsAt: window.resetsAt, observedAt: window.fetchedAt)
                continue
            }
            let elapsed = window.fetchedAt.timeIntervalSince(track.observedAt)
            // A new period (reset moved or usage fell) starts the window over.
            if Self.isNewPeriod(window.resetsAt, after: track.resetsAt) || window.utilization < track.utilization {
                next[window.key] = Track(utilization: window.utilization, resetsAt: window.resetsAt, observedAt: window.fetchedAt)
                continue
            }
            // Not refetched, or too close together to measure; keep the older sample.
            guard elapsed >= 1 else {
                next[window.key] = track
                continue
            }
            let delta = window.utilization - track.utilization
            measured = true
            if delta > 0 { moved = true }
            let sample = delta / elapsed
            track.velocity = track.velocity.map { Self.smoothing * sample + (1 - Self.smoothing) * $0 } ?? sample
            track.utilization = window.utilization
            track.observedAt = window.fetchedAt
            next[window.key] = track
        }
        tracks = next
        // A first sample has nothing to compare with, so it says nothing about idleness.
        if moved {
            idleStreak = 0
        } else if measured {
            idleStreak += 1
        }
    }

    /// Local CLI activity: usage is about to move, so drop the idle back-off.
    mutating func noteActivity() {
        idleStreak = 0
    }

    /// Seconds from `now` until the next refresh.
    func delay(now: Date, isLowPowerMode: Bool, notBefore: Date?) -> TimeInterval {
        var delay = tracks.values.compactMap(Self.dueDelay).min() ?? idleDelay
        if isLowPowerMode { delay *= Self.lowPowerFactor }
        delay = min(max(delay, Self.minimumDelay), Self.maximumDelay)

        // Land just after the soonest reset, so the window shows its new period.
        let resets = tracks.values.compactMap(\.resetsAt).filter { $0 > now }
        if let reset = resets.min() {
            delay = min(delay, max(reset.timeIntervalSince(now) + Self.resetGrace, Self.resetGrace))
        }

        // Never shorten a provider's Retry-After, even past the maximum.
        if let notBefore {
            delay = max(delay, notBefore.timeIntervalSince(now))
        }
        return delay
    }

    private var idleDelay: TimeInterval {
        min(Self.baseDelay * pow(Self.backoffFactor, Double(idleStreak)), Self.maximumDelay)
    }

    /// Providers can report the same reset a few seconds apart between fetches,
    /// so only a real move of the reset time marks a new period.
    private static func isNewPeriod(_ resetsAt: Date?, after previous: Date?) -> Bool {
        switch (resetsAt, previous) {
        case (nil, nil): false
        case let (current?, previous?): abs(current.timeIntervalSince(previous)) > 60
        default: true
        }
    }

    /// Time until a moving window has probably moved one step, or `nil` while idle.
    private static func dueDelay(_ track: Track) -> TimeInterval? {
        guard let velocity = track.velocity, velocity > movingVelocity, track.utilization < 100 else { return nil }
        let headroom = 100 - track.utilization
        var step = min(max(headroom / 10, minimumStep), maximumStep)
        if let threshold = thresholds.first(where: { $0 > track.utilization }) {
            step = min(step, max(threshold - track.utilization, 0.5))
        }
        return step / velocity
    }
}
