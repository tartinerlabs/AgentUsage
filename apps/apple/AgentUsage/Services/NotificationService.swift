//
//  NotificationService.swift
//  AgentUsage
//

import Foundation
import AgentUsageKit
import OSLog
import UserNotifications

protocol UserNotificationCenterClient: Actor {
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func permissionState() async -> NotificationPermissionState
    func add(_ request: UNNotificationRequest) async throws
    func pendingNotificationIdentifiers() async -> [String]
    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) async
}

actor SystemUserNotificationCenterClient: UserNotificationCenterClient {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        try await center.requestAuthorization(options: options)
    }

    func permissionState() async -> NotificationPermissionState {
        let settings = await center.notificationSettings()
        return Self.permissionState(for: settings.authorizationStatus)
    }

    nonisolated static func permissionState(
        for authorizationStatus: UNAuthorizationStatus
    ) -> NotificationPermissionState {
        switch authorizationStatus {
        #if os(iOS)
        case .authorized, .provisional, .ephemeral:
            return .authorized
        #else
        case .authorized, .provisional:
            return .authorized
        #endif
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        @unknown default:
            return .denied
        }
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }

    func pendingNotificationIdentifiers() async -> [String] {
        await withCheckedContinuation { continuation in
            center.getPendingNotificationRequests { requests in
                continuation.resume(returning: requests.map(\.identifier))
            }
        }
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) async {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }
}

actor NotificationService: NotificationServiceProtocol {
    static let shared = NotificationService()

    private let notificationCenter: any UserNotificationCenterClient
    private nonisolated let settingsProvider: @Sendable () -> NotificationSettings

    private struct WindowKey: Hashable {
        let provider: Provider
        let windowID: UsageWindowID
    }

    /// The last reading of each limit since launch, with the levels that were passed or alerted
    /// in its period. Kept here because a provider can leave a limit out of a reading.
    private var tracked: [WindowKey: (usage: UsageWindow, passed: Set<Int>)] = [:]

    private let defaults: UserDefaults
    private static let extraUsageKey = "extraUsageAlertedLimits"

    /// Each provider's last reading with limits since launch, to see whether spend went up.
    private var lastReadings: [Provider: ProviderUsageSnapshot] = [:]

    /// The full limits whose extra usage the user has been told about, with when they reset.
    /// Saved, because a relaunch could not tell whether spend that goes up is news.
    private func extraUsageLimits(of provider: Provider) -> [String: Date] {
        defaults.dictionary(forKey: Self.extraUsageKey)?[provider.rawValue] as? [String: Date] ?? [:]
    }

    private func setExtraUsageLimits(_ limits: [String: Date], of provider: Provider) {
        guard limits != extraUsageLimits(of: provider) else { return }
        var saved = defaults.dictionary(forKey: Self.extraUsageKey) ?? [:]
        saved[provider.rawValue] = limits
        defaults.set(saved, forKey: Self.extraUsageKey)
    }

    init(
        notificationCenter: any UserNotificationCenterClient = SystemUserNotificationCenterClient(),
        settingsProvider: @escaping @Sendable () -> NotificationSettings = {
            NotificationSettings.load()
        },
        defaults: UserDefaults = .standard
    ) {
        self.notificationCenter = notificationCenter
        self.settingsProvider = settingsProvider
        self.defaults = defaults
    }

    // MARK: - Opening alerts

    private static let providerKey = "provider"

    /// The provider an alert is about. Alerts that earlier versions scheduled don't say.
    nonisolated static func provider(in userInfo: [AnyHashable: Any]) -> Provider? {
        (userInfo[providerKey] as? String).flatMap(Provider.init(rawValue:))
    }

    // MARK: - Settings

    /// Get current notification settings
    nonisolated var settings: NotificationSettings {
        settingsProvider()
    }

    // MARK: - Permissions

    func requestPermission() async -> Bool {
        do {
            let granted = try await notificationCenter.requestAuthorization(
                options: [.alert, .sound, .badge]
            )
            return granted
        } catch {
            Logger.notifications.error("Notification permission error: \(error.localizedDescription)")
            return false
        }
    }

    func checkPermission() async -> Bool {
        await permissionState().canDeliverNotifications
    }

    func permissionState() async -> NotificationPermissionState {
        await notificationCenter.permissionState()
    }

    // MARK: - Threshold Notifications

    /// Check for threshold crossings and send notifications
    /// - Parameters:
    ///   - oldSnapshot: Previous usage snapshot for the same provider (nil on first fetch)
    ///   - newSnapshot: Current usage snapshot
    func checkThresholdCrossings(
        oldSnapshot: ProviderUsageSnapshot?,
        newSnapshot: ProviderUsageSnapshot
    ) async {
        let currentSettings = settings
        let provider = newSnapshot.provider
        // What the app finds when it first reads a provider is not news. A limit that joins later
        // is: some are left out until they are used, or right after a reset.
        let isFirstReading = !tracked.keys.contains { $0.provider == provider }

        // Windows are matched by ID; providers may reorder them between fetches.
        for newUsage in newSnapshot.windows {
            await checkWindow(
                provider: provider,
                oldUsage: oldSnapshot?.windows.first { $0.windowID == newUsage.windowID },
                newUsage: newUsage,
                readAt: newSnapshot.fetchedAt,
                isFirstReading: isFirstReading,
                thresholds: currentSettings[provider, newUsage.windowID].thresholds
            )
        }

        if currentSettings.notifyExtraUsage {
            await checkExtraUsage(from: oldSnapshot, to: newSnapshot)
        }
    }

    /// Alerts once when usage starts to be billed beyond the plan: a limit goes past 100%, or
    /// spend goes up while a limit is full, because a provider can stop counting at 100%. Spend
    /// that goes up with no full limit is left alone, because it can arrive after the reset.
    private func checkExtraUsage(from old: ProviderUsageSnapshot?, to new: ProviderUsageSnapshot) async {
        // The caller's reading is the cached one after a relaunch, and newer than the last one
        // seen here when the alert was off in between.
        let previous = [old, lastReadings[new.provider]].compactMap(\.self)
            .filter { !$0.windows.isEmpty }
            .max { $0.fetchedAt < $1.fetchedAt }
        guard !new.windows.isEmpty, new.fetchedAt >= previous?.fetchedAt ?? .distantPast else { return }
        lastReadings[new.provider] = new

        var told = extraUsageLimits(of: new.provider)
        for window in new.windows {
            guard let resetsAt = told[window.windowID.rawValue] else { continue }
            if !window.isAtLimit || Self.isNextPeriod(window, after: resetsAt, readAt: new.fetchedAt) {
                told[window.windowID.rawValue] = nil
            }
        }

        var hasSpent = false
        if let before = previous?.extraUsage?.used, let after = new.extraUsage?.used {
            hasSpent = after - before > 0.005
        }
        let full = new.windows.filter { $0.isAtLimit && !$0.isOneTime }
        var hasStarted = false
        for window in full where told[window.windowID.rawValue] == nil {
            let before = previous?.windows.first { $0.windowID == window.windowID }
            if let before, !Self.hasReset(from: before, to: window, readAt: new.fetchedAt) {
                if before.isUsingExtraUsage {
                    // Under way before this could be saved.
                    told[window.windowID.rawValue] = window.resetsAt
                } else if window.isUsingExtraUsage || hasSpent {
                    hasStarted = true
                }
            } else if window.isUsingExtraUsage {
                // First-observation suppression applies to extra usage too.
                if previous == nil { told[window.windowID.rawValue] = window.resetsAt } else { hasStarted = true }
            }
        }

        // While one of the plan's own limits is full, billing goes on, whichever limit joins it.
        let goesOn = full.contains { told[$0.windowID.rawValue] != nil && $0.sideLimitName == nil }
        if hasStarted || goesOn {
            for window in full { told[window.windowID.rawValue] = window.resetsAt }
        }
        // Saved before sending: another check can run while that waits.
        setExtraUsageLimits(told, of: new.provider)
        if hasStarted, !goesOn {
            await sendExtraUsageNotification(provider: new.provider, cost: new.extraUsage)
        }
    }

    /// Whether `window` belongs to a later period than the one that ended at `resetsAt`: about
    /// a full period later. Less is the same reset, moved.
    private static func isNextPeriod(_ window: UsageWindow, after resetsAt: Date, readAt: Date) -> Bool {
        guard window.totalDuration > 0 else { return resetsAt < readAt && window.resetsAt.timeIntervalSince(readAt) > 60 }
        return window.resetsAt.timeIntervalSince(resetsAt) >= window.totalDuration * 0.9
    }

    /// Whether the limit has reset since `old` was read, so its percentage says nothing about
    /// `new`.
    private static func hasReset(from old: UsageWindow, to new: UsageWindow, readAt: Date) -> Bool {
        // Using a banked reset empties a limit early.
        if old.utilization - new.utilization >= 25 { return true }
        // A reset time that was missing reads as the moment of the fetch, so nothing has passed.
        if let measuredAt = old.measuredAt, abs(old.resetsAt.timeIntervalSince(measuredAt)) < 1 { return false }
        if isNextPeriod(new, after: old.resetsAt, readAt: readAt) { return true }
        // Usage that fell after the old reset passed, in a period that is shorter than usual.
        return new.utilization < old.utilization && readAt >= old.resetsAt && new.resetsAt.timeIntervalSince(readAt) > 60
    }

    private func checkWindow(
        provider: Provider,
        oldUsage: UsageWindow?,
        newUsage: UsageWindow,
        readAt: Date,
        isFirstReading: Bool,
        thresholds: [Int]
    ) async {
        let key = WindowKey(provider: provider, windowID: newUsage.windowID)
        let last = tracked[key]
        // The caller's reading is the cached one after a relaunch, and newer than the tracked one
        // when alerts were off in between.
        let previous = [oldUsage, last?.usage].compactMap(\.self)
            .max { ($0.measuredAt ?? .distantPast) < ($1.measuredAt ?? .distantPast) }
        // Refreshes can overlap, so an older reading can arrive last. It would look like a reset.
        if let previousAt = previous?.measuredAt, readAt < previousAt { return }

        var passed: Set<Int> = []
        if let last, !Self.hasReset(from: last.usage, to: newUsage, readAt: readAt) {
            passed = last.passed
        }
        if let previous {
            if !Self.hasReset(from: previous, to: newUsage, readAt: readAt) {
                passed.formUnion(thresholds.filter { previous.percentUsed >= $0 })
            }
        } else if isFirstReading {
            passed.formUnion(thresholds.filter { newUsage.percentUsed >= $0 })
        }
        let crossed = thresholds.filter { newUsage.percentUsed >= $0 && !passed.contains($0) }

        // Recorded before sending: another check can run while that waits.
        tracked[key] = (newUsage, passed.union(crossed))

        // A long gap between observations (Mac asleep, iOS suspended) can jump past
        // several thresholds at once. Alert only for the highest instead of delivering
        // a burst of stale lower alerts.
        if let highest = crossed.max() {
            await sendNotification(
                provider: provider,
                threshold: highest,
                usage: newUsage
            )
        }
    }

    // MARK: - Test Notifications

    func sendTestNotification() async -> NotificationTestResult {
        switch await permissionState() {
        case .notDetermined:
            let granted = await requestPermission()
            if !granted {
                return await permissionState() == .denied
                    ? .permissionDenied
                    : .failed("Notification permission could not be granted.")
            }
        case .denied:
            return .permissionDenied
        case .authorized:
            break
        }

        let content = UNMutableNotificationContent()
        content.title = "Test Notification"
        content.body = "Usage alerts are working correctly."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )

        do {
            try await notificationCenter.add(request)
            return .sent
        } catch {
            Logger.notifications.error("Failed to send test notification: \(error.localizedDescription)")
            return .failed(error.localizedDescription)
        }
    }

    // MARK: - Scheduled Reset Notifications

    func armResetNotifications(
        from snapshots: [ProviderUsageSnapshot],
        now: Date = Date()
    ) async {
        let hasPermission = await checkPermission()
        let currentSettings = settings
        guard hasPermission, currentSettings.notifyOnReset else {
            await cancelResetNotifications()
            return
        }

        let pending = await notificationCenter.pendingNotificationIdentifiers()
        let pendingReset = Set(pending.filter { $0.hasPrefix(Self.resetNotificationPrefix) })
        // A limit whose alerts are off stays silent when it resets too.
        let candidates = UsageWaitingRoom.resetAlertCandidates(from: snapshots, now: now)
        let desired = candidates.filter { currentSettings[$0.provider, $0.window.windowID] != .off }
        let desiredIDs = Set(desired.map(\.resetNotificationIdentifier))

        let stale = pendingReset.subtracting(desiredIDs)
        // Keep due or overdue requests so a post-reset refresh cannot delete the
        // ping that is about to fire. Only cancel future alerts that are no
        // longer near-limit (usage recovered in the same period).
        let candidateIDs = Set(candidates.map(\.resetNotificationIdentifier))
        let removable = stale.filter { identifier in
            if candidateIDs.contains(identifier) { return true }
            guard let resetAt = Self.resetInstant(fromNotificationIdentifier: identifier) else {
                return true
            }
            return resetAt > now.addingTimeInterval(60)
        }
        if !removable.isEmpty {
            await notificationCenter.removePendingNotificationRequests(withIdentifiers: Array(removable))
        }

        for candidate in desired {
            let identifier = candidate.resetNotificationIdentifier
            if pendingReset.contains(identifier) { continue }
            let interval = candidate.window.resetsAt.timeIntervalSince(now)
            guard interval > 0 else { continue }
            await sendScheduledResetNotification(
                identifier: identifier,
                provider: candidate.provider,
                windowName: candidate.window.displayName,
                timeInterval: max(interval, 1)
            )
        }
    }

    func cancelResetNotifications() async {
        let pending = await notificationCenter.pendingNotificationIdentifiers()
        let resetIDs = pending.filter { $0.hasPrefix(Self.resetNotificationPrefix) }
        guard !resetIDs.isEmpty else { return }
        await notificationCenter.removePendingNotificationRequests(withIdentifiers: resetIDs)
    }

    private static let resetNotificationPrefix = "reset."

    /// `reset.{provider}.{windowID}.{epochSeconds}` — window IDs may contain dots.
    private static func resetInstant(fromNotificationIdentifier identifier: String) -> Date? {
        guard identifier.hasPrefix(resetNotificationPrefix) else { return nil }
        let rest = identifier.dropFirst(resetNotificationPrefix.count)
        guard let lastDot = rest.lastIndex(of: "."),
              let seconds = TimeInterval(rest[rest.index(after: lastDot)...]) else {
            return nil
        }
        return Date(timeIntervalSince1970: seconds)
    }

    /// A window name as it reads mid-sentence, ending in "limit" exactly once:
    /// "Weekly limit" → "weekly limit", "Current session" → "current session limit".
    /// Only plain capitalised words are lowercased, so provider-defined names such
    /// as "GPT-5.3-Codex-Spark" or "API" keep their spelling.
    private static func limitPhrase(for windowName: String) -> String {
        let words = windowName.split(separator: " ").map { word -> String in
            let rest = word.dropFirst()
            let isPlainCapitalized = word.first?.isUppercase == true
                && !rest.isEmpty
                && rest.allSatisfy(\.isLowercase)
            return isPlainCapitalized ? word.lowercased() : String(word)
        }
        if words.last?.lowercased() == "limit" {
            return words.joined(separator: " ")
        }
        return (words + ["limit"]).joined(separator: " ")
    }

    #if DEBUG
    func sendTestResetNotification() async {
        let hasPermission = await checkPermission()
        guard hasPermission else {
            _ = await requestPermission()
            return
        }
        await sendResetNotification(windowName: "Session")
    }
    #endif

    private func sendNotification(
        provider: Provider,
        threshold: Int,
        usage: UsageWindow
    ) async {
        let content = UNMutableNotificationContent()
        content.title = "\(provider.displayName) \(usage.displayName): \(threshold)%"
        content.userInfo = [Self.providerKey: provider.rawValue]

        let limit = Self.limitPhrase(for: usage.displayName)
        if threshold == 100 {
            content.body = "You've reached your \(limit). \(usage.resetDescription())."
        } else {
            content.body = "You've used \(threshold)% of your \(limit). \(usage.resetDescription())."
        }

        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil // Deliver immediately
        )

        do {
            try await notificationCenter.add(request)
        } catch {
            Logger.notifications.error("Failed to send notification: \(error.localizedDescription)")
        }
    }

    private func sendExtraUsageNotification(provider: Provider, cost: ExtraUsageCost?) async {
        let content = UNMutableNotificationContent()
        content.title = "\(provider.displayName) Extra Usage Started"
        content.userInfo = [Self.providerKey: provider.rawValue]
        content.body = if let cost, cost.used > 0.005 {
            "Usage beyond your plan is being billed. You've spent \(cost.formattedUsed) of your \(cost.formattedLimit) limit."
        } else {
            "You've exceeded your plan limit. Usage is now billed at API rates."
        }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )

        do {
            try await notificationCenter.add(request)
        } catch {
            Logger.notifications.error("Failed to send extra usage notification: \(error.localizedDescription)")
        }
    }

    private func sendScheduledResetNotification(
        identifier: String,
        provider: Provider,
        windowName: String,
        timeInterval: TimeInterval
    ) async {
        let content = UNMutableNotificationContent()
        content.title = "\(provider.displayName) \(windowName) reset"
        content.userInfo = [Self.providerKey: provider.rawValue]
        content.body = "Your \(Self.limitPhrase(for: windowName)) has reset."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: timeInterval,
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: trigger
        )

        do {
            try await notificationCenter.add(request)
        } catch {
            Logger.notifications.error("Failed to schedule reset notification: \(error.localizedDescription)")
        }
    }

    private func sendResetNotification(windowName: String) async {
        let content = UNMutableNotificationContent()
        content.title = "\(windowName) Usage Reset"
        content.body = "Your \(Self.limitPhrase(for: windowName)) has reset."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )

        do {
            try await notificationCenter.add(request)
        } catch {
            Logger.notifications.error("Failed to send reset notification: \(error.localizedDescription)")
        }
    }
}
