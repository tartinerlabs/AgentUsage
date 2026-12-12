//
//  RefreshScheduler.swift
//  AgentUsage
//
//  Manages auto-refresh scheduling for usage data
//

import Foundation

/// Manages auto-refresh scheduling for periodic data fetching
@MainActor @Observable
final class RefreshScheduler {
    /// Current refresh interval setting
    var refreshInterval: RefreshFrequency {
        didSet {
            defaults.set(refreshInterval.rawValue, forKey: Self.refreshIntervalKey)
            restartAutoRefresh()
        }
    }

    /// Callback to execute on each refresh
    var onRefresh: (() async -> Void)?

    /// What Adaptive schedules from, read after each scheduled refresh. Without it,
    /// Adaptive falls back to `RefreshFrequency.timeInterval`.
    @ObservationIgnored var adaptiveInputs: (() -> AdaptiveRefreshInputs)?

    /// When the running schedule fires next. `nil` while no schedule is running
    /// (Manual, or stopped) and while a scheduled refresh is in flight.
    private(set) var nextScheduledRefresh: Date?

    /// Local CLI activity is coalesced this long before it pulls a refresh in.
    static let activityDebounce: TimeInterval = 5

    private static let refreshIntervalKey = "refreshInterval"
    private let defaults: UserDefaults
    private let now: () -> Date
    private let isLowPowerMode: () -> Bool
    @ObservationIgnored private var policy = AdaptiveRefreshPolicy()
    /// When Adaptive last folded usage into `policy`.
    @ObservationIgnored private var lastSampleAt: Date?
    /// When CLI activity last pulled a refresh in.
    @ObservationIgnored private var lastActivityPullIn: Date?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var powerStateObserver: (any NSObjectProtocol)?

    init(
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        isLowPowerMode: @escaping () -> Bool = { ProcessInfo.processInfo.isLowPowerModeEnabled }
    ) {
        self.defaults = defaults
        self.now = now
        self.isLowPowerMode = isLowPowerMode
        let savedInterval = defaults.string(forKey: Self.refreshIntervalKey)
        self.refreshInterval = RefreshFrequency(rawValue: savedInterval ?? "") ?? .adaptive
        powerStateObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.powerStateDidChange() }
        }
    }

    isolated deinit {
        refreshTask?.cancel()
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
        }
    }

    /// Start the auto-refresh schedule
    func startAutoRefresh() {
        recordAdaptiveSample()
        restartAutoRefresh()
    }

    /// Stop the auto-refresh schedule
    func stopAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
        nextScheduledRefresh = nil
    }

    /// A local CLI wrote to its logs, so usage is about to move. Bring the next
    /// refresh in to the minimum delay, at most once per `maximumDelay`: a session
    /// that writes logs without moving any quota (another provider, an API key)
    /// must not hold every provider at the floor, and once usage does move, its
    /// measured velocity sets the pace.
    func noteActivity() {
        guard isAdaptiveRunning, let scheduled = nextScheduledRefresh else { return }
        if let lastActivityPullIn,
           now().timeIntervalSince(lastActivityPullIn) < AdaptiveRefreshPolicy.maximumDelay {
            return
        }
        var target = max(
            now().addingTimeInterval(Self.activityDebounce),
            (lastSampleAt ?? .distantPast).addingTimeInterval(AdaptiveRefreshPolicy.minimumDelay)
        )
        if let notBefore = adaptiveInputs?().notBefore {
            target = max(target, notBefore)
        }
        guard target < scheduled else { return }
        policy.noteActivity()
        lastActivityPullIn = now()
        restartAutoRefresh(firstFire: target)
    }

    /// The fixed interval, or for Adaptive the policy's delay from `date`.
    func scheduledDelay(from date: Date) -> TimeInterval? {
        guard let fallback = refreshInterval.timeInterval else { return nil }
        guard refreshInterval == .adaptive, let inputs = adaptiveInputs?() else { return fallback }
        return policy.delay(now: date, isLowPowerMode: isLowPowerMode(), notBefore: inputs.notBefore)
    }

    private var isAdaptiveRunning: Bool {
        refreshInterval == .adaptive && refreshTask != nil && adaptiveInputs != nil
    }

    private func recordAdaptiveSample() {
        guard refreshInterval == .adaptive, let inputs = adaptiveInputs?() else { return }
        policy.record(inputs.windows)
        lastSampleAt = now()
    }

    /// Low Power Mode stretches Adaptive's delay, so re-plan the pending refresh.
    private func powerStateDidChange() {
        guard isAdaptiveRunning, let scheduled = nextScheduledRefresh else { return }
        let base = lastSampleAt ?? now()
        guard let delay = scheduledDelay(from: base) else { return }
        var fireAt = max(base.addingTimeInterval(delay), now().addingTimeInterval(Self.activityDebounce))
        // Keep a pull-in from CLI activity that has not fired yet.
        if let lastActivityPullIn, lastActivityPullIn > base {
            fireAt = min(fireAt, scheduled)
        }
        restartAutoRefresh(firstFire: fireAt)
    }

    /// Restart the auto-refresh schedule, firing first at `firstFire` when given.
    private func restartAutoRefresh(firstFire: Date? = nil) {
        refreshTask?.cancel()
        refreshTask = nil

        guard let delay = scheduledDelay(from: now()) else {
            nextScheduledRefresh = nil
            return
        }

        let firstFireAt = firstFire ?? now().addingTimeInterval(delay)
        nextScheduledRefresh = firstFireAt
        refreshTask = Task {
            var fireAt = firstFireAt
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(max(0, fireAt.timeIntervalSince(now()))))
                // A cancelled loop must not write: a newer schedule owns the date.
                guard !Task.isCancelled else { return }
                nextScheduledRefresh = nil
                await onRefresh?()
                guard !Task.isCancelled else { return }
                recordAdaptiveSample()
                // The next sleep starts once the refresh finishes.
                guard let next = scheduledDelay(from: now()) else { return }
                fireAt = now().addingTimeInterval(next)
                nextScheduledRefresh = fireAt
            }
        }
    }
}

/// Refresh frequency options
enum RefreshFrequency: String, CaseIterable, Identifiable, Sendable {
    case adaptive = "adaptive"
    case manual = "manual"
    case oneMinute = "1min"
    case twoMinutes = "2min"
    case fiveMinutes = "5min"
    case fifteenMinutes = "15min"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .adaptive: return "Adaptive"
        case .manual: return "Manual"
        case .oneMinute: return "1 minute"
        case .twoMinutes: return "2 minutes"
        case .fiveMinutes: return "5 minutes"
        case .fifteenMinutes: return "15 minutes"
        }
    }

    var timeInterval: TimeInterval? {
        switch self {
        case .adaptive:
            #if os(macOS)
            return ProcessInfo.processInfo.isLowPowerModeEnabled ? 900 : 300
            #else
            return 300
            #endif
        case .manual: return nil
        case .oneMinute: return 60
        case .twoMinutes: return 120
        case .fiveMinutes: return 300
        case .fifteenMinutes: return 900
        }
    }
}
