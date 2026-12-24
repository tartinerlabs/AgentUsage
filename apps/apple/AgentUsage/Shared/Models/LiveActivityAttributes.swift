//
//  LiveActivityAttributes.swift
//  AgentUsage
//
//  Shared Live Activity types for both main app and widget extension
//

#if os(iOS)
import ActivityKit
import AgentUsageKit
import Foundation

// MARK: - Live Activity Attributes

/// Whether the selected window can currently show trustworthy usage values.
nonisolated enum UsageActivityAvailability: String, Codable, Hashable, Sendable {
    case available
    case awaitingRefresh
    case unavailable
    case reset
}

/// Attributes for an Agent Usage Live Activity.
///
/// `selectedMetric` remains the sole fixed property so activities created by
/// older versions continue to decode. Provider/window identity lives in the
/// dynamic state, which also lets an existing activity switch selections.
/// `nonisolated` so ActivityKit, which consumes this conformance from its own
/// concurrent contexts, is not blocked by the project's MainActor default isolation.
nonisolated struct AgentUsageLiveActivityAttributes: ActivityAttributes {
    /// Fixed legacy display-name fallback set when the activity starts.
    var selectedMetric: String

    /// Dynamic properties updated over time
    public struct ContentState: Codable, Hashable {
        var percentUsed: Int
        var timeUntilReset: String
        /// Threshold status, still written so older builds can decode the state.
        /// The views show pace from `paceWindow` instead.
        var statusRaw: String  // "onTrack", "warning", "critical"

        /// Provider-neutral fields added after the initial Claude-only schema.
        /// They must remain optional so existing activities decode after upgrade.
        var selection: UsageActivitySelection?
        var windowDisplayName: String?
        var resetsAt: Date?
        var fetchedAt: Date?
        var availabilityRaw: String?
        /// The window's length, so the views can project pace and draw the
        /// elapsed region. 0 for a one-time allowance. Optional so states written
        /// before pace decode; without it the pace has no estimate.
        var totalDuration: TimeInterval?
        /// Whether the provider has locked the window. Optional for the same reason.
        var isLocked: Bool?
        /// The window's short glance name (`UsageWindow.limitName`: "Session",
        /// "Week", "5 hours"). Optional so earlier states decode; `paceWindow`
        /// cannot always rebuild it because it drops the window's model scope.
        var windowLimitName: String?

        var status: UsageStatus {
            UsageStatus(rawValue: statusRaw) ?? .onTrack
        }

        /// The pinned window rebuilt from the state, for `pace(at:)`, `paceLabel(at:)`
        /// and `PaceBar`. A state with no reset date reads as having none.
        var paceWindow: UsageWindow {
            UsageWindow(
                utilization: Double(percentUsed),
                resetsAt: resetsAt ?? .distantFuture,
                windowID: selection?.windowID ?? UsageWindowID(rawValue: UsageWindowType.custom.rawValue),
                displayName: windowDisplayName ?? "",
                totalDuration: totalDuration ?? 0,
                lockedReason: isLocked == true ? "locked" : nil
            ).measured(at: fetchedAt)
        }

        /// Short window name for the glance header ("Claude · Session"), falling
        /// back to the rebuilt window's name for states written before the field.
        var limitName: String {
            if let windowLimitName, !windowLimitName.isEmpty { return windowLimitName }
            return paceWindow.limitName
        }

        var availability: UsageActivityAvailability {
            guard let availabilityRaw else { return .available }
            return UsageActivityAvailability(rawValue: availabilityRaw) ?? .unavailable
        }

        var provider: AgentUsageKit.Provider {
            selection?.provider ?? .claude
        }

        /// Only the visual progress is clamped. The percentage label can still
        /// communicate legitimate over-limit usage above 100%.
        var normalizedProgress: Double {
            min(max(Double(percentUsed) / 100, 0), 1)
        }

        /// Legacy Claude-only state construction.
        init(from window: UsageWindow) {
            self.percentUsed = window.percentUsed
            self.timeUntilReset = window.timeUntilReset
            self.statusRaw = window.status.rawValue
            self.selection = nil
            self.windowDisplayName = nil
            self.resetsAt = nil
            self.fetchedAt = nil
            self.availabilityRaw = nil
            self.totalDuration = nil
            self.isLocked = nil
            self.windowLimitName = nil
        }

        init(
            percentUsed: Int,
            timeUntilReset: String,
            statusRaw: String,
            selection: UsageActivitySelection? = nil,
            windowDisplayName: String? = nil,
            resetsAt: Date? = nil,
            fetchedAt: Date? = nil,
            availabilityRaw: String? = nil,
            totalDuration: TimeInterval? = nil,
            isLocked: Bool? = nil,
            windowLimitName: String? = nil
        ) {
            self.percentUsed = percentUsed
            self.timeUntilReset = timeUntilReset
            self.statusRaw = statusRaw
            self.selection = selection
            self.windowDisplayName = windowDisplayName
            self.resetsAt = resetsAt
            self.fetchedAt = fetchedAt
            self.availabilityRaw = availabilityRaw
            self.totalDuration = totalDuration
            self.isLocked = isLocked
            self.windowLimitName = windowLimitName
        }

        init(
            selection: UsageActivitySelection,
            window: UsageWindow,
            fetchedAt: Date,
            availability: UsageActivityAvailability = .available
        ) {
            self.init(
                percentUsed: window.percentUsed,
                timeUntilReset: window.timeUntilReset,
                statusRaw: window.status.rawValue,
                selection: selection,
                windowDisplayName: window.displayName,
                resetsAt: window.resetsAt,
                fetchedAt: fetchedAt,
                availabilityRaw: availability.rawValue,
                totalDuration: window.isOneTime ? 0 : window.totalDuration,
                isLocked: window.lockedReason != nil,
                windowLimitName: window.limitName
            )
        }
    }
}
#endif
