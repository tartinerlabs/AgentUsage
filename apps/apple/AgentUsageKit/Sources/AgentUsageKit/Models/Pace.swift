//
//  Pace.swift
//  AgentUsageKit
//
//  Whether a rate window's allowance lasts until it resets, projected from the
//  usage so far. Visual surfaces show this; notifications keep `UsageStatus`.
//

import Foundation
import SwiftUI

// MARK: - Pace

public enum Pace: String, Sendable, Equatable {
    /// At the current rate, the allowance lasts until the window resets.
    case onTrack
    /// At the current rate, the allowance runs out before the window resets.
    case runsOutEarly
    /// The window is at or past its limit, or the provider has locked it.
    case limitReached

    /// System status colours. Always pair them with `symbol` and words.
    public var tint: Color {
        switch self {
        case .onTrack: .green
        case .runsOutEarly: .orange
        case .limitReached: .red
        }
    }

    public var symbol: String {
        switch self {
        case .onTrack: "checkmark.circle.fill"
        case .runsOutEarly: "exclamationmark.triangle.fill"
        case .limitReached: "xmark.octagon.fill"
        }
    }

    public var label: String {
        switch self {
        case .onTrack: "On track"
        case .runsOutEarly: "Runs out early"
        case .limitReached: "Limit reached"
        }
    }
}

// MARK: - UsageWindow pace

extension UsageWindow {
    /// The share of the window that must have elapsed before a run-out is projected.
    /// Earlier than this, a few minutes of heavy use would extrapolate to a false alarm.
    public static let minimumElapsedFractionForEstimate = 0.25

    /// Utilization (percent) at which a run-out is projected before
    /// `minimumElapsedFractionForEstimate`. A short burst does not use half the
    /// allowance, so at this level the projection is no longer a false alarm.
    public static let minimumUtilizationForEarlyEstimate = 50.0

    /// Words shown with a green pace before a projection is possible
    /// (`hasProjection(at:)` is false but the window has an elapsed fraction).
    public static let tooEarlyToEstimateLabel = "Too early to estimate"

    /// Words shown with a green pace for a window that can never be projected:
    /// no window length, no reset date, or a one-time allowance.
    public static let noEstimateLabel = "No estimate"

    /// When a banked reset that refills this limit expires, if that is under 24 hours away and
    /// before the limit renews by itself. The pace is then measured against it, because whatever
    /// is unused when the reset expires is lost.
    public func resetToUseBy(at now: Date) -> Date? {
        bankedResets?.expiryToUseBy(refilling: self, at: now)
    }

    /// What the pace is measured against: `resetToUseBy(at:)`, or else the limit's own reset.
    private func paceDeadline(at now: Date) -> Date {
        resetToUseBy(at: now) ?? resetsAt
    }

    /// How much of the time to the pace's deadline has elapsed at `now`, 0-1. That is the whole
    /// window, except while a banked reset is about to expire (`resetToUseBy(at:)`).
    ///
    /// nil when the window has no length (`totalDuration <= 0`), no reset date,
    /// is a one-time allowance, or has already reset. Decided by `totalDuration`
    /// rather than `windowType`, because Grok and Antigravity `.custom` windows carry
    /// real durations.
    public func elapsedFraction(at now: Date) -> Double? {
        elapsedFraction(at: now, until: paceDeadline(at: now))
    }

    private func elapsedFraction(at date: Date, until deadline: Date) -> Double? {
        let length = totalDuration - resetsAt.timeIntervalSince(deadline)
        guard length > 0, hasResetDate, !isOneTime, !isExpired(from: date) else {
            return nil
        }
        let elapsed = totalDuration - resetsAt.timeIntervalSince(date)
        return min(max(elapsed / length, 0), 1)
    }

    /// When the allowance runs out at the average rate so far: a straight line from
    /// the window's start through the utilization at `measuredAt`. It stays put until usage
    /// is read again, so it can have passed by `now`.
    ///
    /// nil when `hasProjection(at:)` is false or nothing has been used.
    public func projectedRunOut(at now: Date) -> Date? {
        guard hasProjection(at: now), utilization > 0 else {
            return nil
        }
        let start = resetsAt.addingTimeInterval(-totalDuration)
        let elapsed = (measuredAt ?? now).timeIntervalSince(start)
        return start.addingTimeInterval(elapsed * 100 / utilization)
    }

    /// Utilization (percent) at `date`, on the same line as `projectedRunOut(at:)`. nil when that is.
    public func projectedUtilization(at date: Date, now: Date) -> Double? {
        guard projectedRunOut(at: now) != nil else { return nil }
        let start = resetsAt.addingTimeInterval(-totalDuration)
        return utilization * date.timeIntervalSince(start) / (measuredAt ?? now).timeIntervalSince(start)
    }

    /// Pace as of an explicit moment. Widgets pass their entry date; see `status(from:)`.
    ///
    /// nil once the window's reset date has passed: a recurring window has rolled
    /// over (`hasRolledOver(from:)`) and its usage belongs to the previous period,
    /// and a one-time allowance has expired. Surfaces show a neutral state rather
    /// than a pace colour. Otherwise
    /// `limitReached` applies at any time, and the window runs out early only when
    /// the projected run-out falls strictly before `resetsAt`, or before a banked reset that
    /// is about to expire (`resetToUseBy(at:)`); with no projection yet it stays `onTrack`.
    public func pace(at now: Date) -> Pace? {
        if isExpired(from: now) { return nil }
        if isAtLimit || lockedReason != nil { return .limitReached }
        if let runOut = projectedRunOut(at: now), runOut < paceDeadline(at: now) { return .runsOutEarly }
        return .onTrack
    }

    /// Status words for the pace: `Pace.label`, except that a green window makes
    /// no "on track" claim without a projection. It reads "No estimate" when it has
    /// no elapsed fraction at all, and "Too early to estimate" while
    /// `hasProjection(at:)` is false. nil when `pace(at:)` is nil.
    public func paceLabel(at now: Date) -> String? {
        guard let pace = pace(at: now) else { return nil }
        guard pace == .onTrack else { return pace.label }
        guard elapsedFraction(at: now) != nil else { return Self.noEstimateLabel }
        if !hasProjection(at: now) {
            return Self.tooEarlyToEstimateLabel
        }
        return pace.label
    }

    /// Whether the pace rests on a projection at `now`: enough of the window had
    /// elapsed at `measuredAt` (`minimumElapsedFractionForEstimate`) to say whether it lasts, or
    /// enough is used (`minimumUtilizationForEarlyEstimate`) that it cannot be a burst.
    /// False exactly when `paceLabel(at:)` reads "No estimate" or "Too early to
    /// estimate" for a green window, and for a window past its reset. Glance
    /// surfaces draw a green check only when this is true.
    public func hasProjection(at now: Date) -> Bool {
        guard !isExpired(from: now), let fraction = elapsedFraction(at: measuredAt ?? now, until: paceDeadline(at: now))
        else { return false }
        return fraction >= Self.minimumElapsedFractionForEstimate
            || (fraction > 0 && utilization >= Self.minimumUtilizationForEarlyEstimate)
    }

    /// Run-out phrase for a window that `runsOutEarly`: "Runs out 3:40 pm" today,
    /// "Runs out Fri" within the coming week, "Runs out 1 Jan" after that.
    /// `approximate` reads "Runs out about 3:40 pm" (the Live Activity's wording).
    /// "May have run out" once that time has passed and usage has not been read since.
    /// nil unless `pace(at:)` is `.runsOutEarly`.
    public func runOutText(
        at now: Date,
        approximate: Bool = false,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String? {
        guard pace(at: now) == .runsOutEarly, let runOut = projectedRunOut(at: now) else { return nil }
        guard runOut > now else { return "May have run out" }
        let clock = Self.runOutClockLabel(for: runOut, now: now, calendar: calendar, locale: locale)
        return approximate ? "Runs out about \(clock)" : "Runs out \(clock)"
    }

    /// Clock label of a projected run-out without a verb: the time alone today,
    /// the weekday alone within the coming week, and the date alone after that.
    public static func runOutClockLabel(
        for runOut: Date,
        now: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        var style: Date.FormatStyle
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: runOut)
        ).day ?? 0
        if days == 0 {
            style = Date.FormatStyle(date: .omitted, time: .shortened)
        } else if abs(days) < 7 {
            style = Date.FormatStyle().weekday(.abbreviated)
        } else {
            style = Date.FormatStyle().day().month(.abbreviated)
        }
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = locale
        return runOut.formatted(style)
    }

    // MARK: Reset clock text

    /// Absolute reset phrase: "Resets 4:52 pm", "Resets Thu 9 am", "Resets 1 Jan".
    /// One-time allowances say "Expires". A time that has passed reads
    /// "Reset at 4:52 pm" ("Expired at" for one-time allowances).
    public func resetClockText(
        at now: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        if !hasResetDate { return isOneTime ? "No expiry" : "No reset date" }
        let clock = Self.resetClockLabel(for: resetsAt, now: now, calendar: calendar, locale: locale)
        if resetsAt <= now {
            return isOneTime ? "Expired at \(clock)" : "Reset at \(clock)"
        }
        return isOneTime ? "Expires \(clock)" : "Resets \(clock)"
    }

    /// What to do by when: "Use reset by 3:59 pm" while a banked reset is about to expire
    /// (`resetToUseBy(at:)`), otherwise `resetClockText(at:)`. Not "Resets", because the limit
    /// refills then only if the reset is used.
    public func deadlineClockText(
        at now: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        guard let expiry = resetToUseBy(at: now) else {
            return resetClockText(at: now, calendar: calendar, locale: locale)
        }
        return "Use reset by \(Self.resetClockLabel(for: expiry, now: now, calendar: calendar, locale: locale))"
    }

    /// Whether a countdown accompanies the clock time: only for a reset under 24
    /// hours away, so weekly and monthly rows stay short. Views render the
    /// countdown with the system relative date style.
    public func showsResetCountdown(at now: Date) -> Bool {
        guard hasResetDate else { return false }
        let remaining = resetsAt.timeIntervalSince(now)
        return remaining > 0 && remaining < 24 * 60 * 60
    }

    /// Clock time of a reset without a verb: the time alone today, the weekday and
    /// time within the coming week, and the date alone from the same weekday next
    /// week onward (where a weekday would be ambiguous).
    public static func resetClockLabel(
        for resetsAt: Date,
        now: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        var style: Date.FormatStyle
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: resetsAt)
        ).day ?? 0
        if days == 0 {
            style = Date.FormatStyle(date: .omitted, time: .shortened)
        } else if abs(days) < 7 {
            style = Date.FormatStyle().weekday(.abbreviated).hour().minute()
        } else {
            style = Date.FormatStyle().day().month(.abbreviated)
        }
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = locale
        return resetsAt.formatted(style)
    }
}

// MARK: - Banked resets

extension RateLimitResetCredits {
    /// Whether a banked reset that refills `window` can be used at `date`: it has not expired
    /// and no cooldown is running. Every Codex reset refills its weekly limit; Claude reports
    /// which of its resets do. A reset does not unlock a locked limit.
    public func canRefill(_ window: UsageWindow, at date: Date, now: Date) -> Bool {
        guard window.lockedReason == nil, (cooldownUntil ?? .distantPast) <= date else { return false }
        switch window.windowType {
        case .session:
            return sessionExpirations.contains { $0 > date }
        case .opus:
            return weeklyExpirations.contains { $0 > date }
        case .codexWeekly:
            // Codex can report how many are left without when they expire.
            return expirations.isEmpty ? availableCount > 0 && date <= now : expirations.contains { $0 > date }
        default:
            return false
        }
    }

    /// When each reset that refills the weekly limit `window` expires, soonest first. Every Codex
    /// reset does; Claude reports which of its resets do. Empty for any other limit.
    private func expirations(refilling window: UsageWindow) -> [Date] {
        switch window.windowType {
        case .opus: weeklyExpirations
        case .codexWeekly: expirations
        default: []
        }
    }

    /// See `UsageWindow.resetToUseBy(at:)`. nil when no reset can be used before it expires, or
    /// when the report is too old to say that one is still left.
    func expiryToUseBy(refilling window: UsageWindow, at now: Date) -> Date? {
        guard availableCount > 0, checkedAt == nil || isRecentReport(at: now),
              window.lockedReason == nil, window.hasResetDate
        else { return nil }
        let usableFrom = max(cooldownUntil ?? now, now)
        guard let expiry = expirations(refilling: window).first(where: { $0 > usableFrom }),
              expiry < window.resetsAt, expiry.timeIntervalSince(now) < 24 * 60 * 60
        else { return nil }
        return expiry
    }

    /// How far the weekly limit gets before the first reset that refills it expires. nil when the
    /// limit renews by itself before that, has been reached, or cannot be projected yet.
    public func paceNote(weekly: UsageWindow, at now: Date) -> String? {
        guard let expiry = expirations(refilling: weekly).first, expiry > now, expiry < weekly.resetsAt,
              weekly.pace(at: now) != .limitReached,
              let runOut = weekly.projectedRunOut(at: now),
              let used = weekly.projectedUtilization(at: expiry, now: now)
        else { return nil }
        guard runOut < expiry else {
            return "At this pace, you’ll have used about \(Int(used.rounded()))% when this expires."
        }
        let isUsable = (cooldownUntil ?? .distantPast) <= max(runOut, now)
        guard runOut > now else {
            return "You may have run out already." + (isUsable ? " You can use this now." : "")
        }
        return "At this pace, you’ll run out before this expires." + (isUsable ? " You can use it then." : "")
    }
}
