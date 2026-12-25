//
//  UsageViewModelTests.swift
//  AgentUsageTests
//
//  Tests for UsageViewModel state management and business logic
//

import Testing
import Foundation
#if os(iOS)
import UIKit
#endif
@testable import AgentUsage
@testable import AgentUsageKit

// MARK: - ViewModel Initial State Tests

@Suite("UsageViewModel Initial State")
struct UsageViewModelInitialStateTests {

    @Test @MainActor func initialStateIsCorrect() async {
        let testDefaults = TestUserDefaults()
        #if os(macOS)
        let mockCredentials = MockCredentialProvider()
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        #expect(viewModel.snapshot == nil)
        #expect(viewModel.isLoading == false)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.planType == "Free")
        #expect(viewModel.availableProviders.isEmpty)
    }

    @Test @MainActor func defaultRefreshIntervalIsAdaptive() async {
        let testDefaults = TestUserDefaults()
        #if os(macOS)
        let mockCredentials = MockCredentialProvider()
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        #expect(viewModel.refreshInterval == .adaptive)
    }

    @Test @MainActor func cachedProviderSnapshotsLoadWithoutClaudeDependency() async {
        let testDefaults = TestUserDefaults()
        let fetchedAt = Date()
        let codexSnapshot = ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                UsageWindow(
                    utilization: 42,
                    resetsAt: Date().addingTimeInterval(3_600),
                    windowType: .codexFiveHour
                ),
            ],
            planName: "Plus",
            fetchedAt: fetchedAt
        )
        let grokSnapshot = ProviderUsageSnapshot(
            provider: .grok,
            windows: [
                UsageWindow(
                    utilization: 24,
                    resetsAt: Date().addingTimeInterval(31 * 24 * 3_600),
                    windowID: "grok.total",
                    displayName: "Total usage",
                    totalDuration: 31 * 24 * 3_600
                ),
            ],
            extraUsage: ExtraUsageCost(used: 7, limit: 50, currencyCode: "USD"),
            planName: "Pro",
            fetchedAt: fetchedAt
        )
        UsageSnapshotStore(defaults: testDefaults.defaults).save(
            snapshot: nil,
            planType: "Free",
            providerSnapshots: [codexSnapshot, grokSnapshot],
            fetchedAt: fetchedAt
        )

        #if os(macOS)
        let viewModel = UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        #expect(viewModel.snapshot == nil)
        #expect(viewModel.usageSnapshot(for: .codex)?.planName == "Plus")
        #expect(viewModel.usageSnapshot(for: .grok) == nil, "Grok is not shipped, so a cached snapshot stays hidden")
        #expect(viewModel.hasProviderData(.codex))
        #expect(!viewModel.hasProviderData(.grok))
        #expect(!viewModel.hasProviderData(.claude))
        // No local-activity timestamps on a quota-only cache, so order is canonical.
        #expect(viewModel.availableProviderSnapshots.map(\.provider) == [.codex])
        #if os(macOS)
        #expect(viewModel.providerDetails[.codex]?.hasTokenUsage == false)
        #expect(viewModel.providerDetails[.codex]?.effortSummaries.isEmpty == true)
        #expect(viewModel.providerDetails[.grok] == nil)
        #endif
    }

    @Test @MainActor func availableProviderSnapshotsFollowUtilizationWhenLastUsedUnknown() async {
        let testDefaults = TestUserDefaults()
        let fetchedAt = Date()
        let claudeSnapshot = UsageSnapshot(
            session: UsageWindow(
                utilization: 12,
                resetsAt: fetchedAt.addingTimeInterval(3_600),
                windowType: .session
            ),
            opus: UsageWindow(
                utilization: 34,
                resetsAt: fetchedAt.addingTimeInterval(7_200),
                windowType: .opus
            ),
            sonnet: nil,
            fetchedAt: fetchedAt
        )
        let grokSnapshot = ProviderUsageSnapshot(
            provider: .grok,
            windows: [
                UsageWindow(
                    utilization: 56,
                    resetsAt: fetchedAt.addingTimeInterval(10_800),
                    windowID: "grok.total",
                    displayName: "Total usage",
                    totalDuration: 30 * 24 * 3_600
                ),
            ],
            planName: "Pro",
            fetchedAt: fetchedAt
        )
        let codexSnapshot = ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                UsageWindow(
                    utilization: 78,
                    resetsAt: fetchedAt.addingTimeInterval(14_400),
                    windowType: .codexFiveHour
                ),
            ],
            planName: "Plus",
            fetchedAt: fetchedAt
        )
        UsageSnapshotStore(defaults: testDefaults.defaults).save(
            snapshot: claudeSnapshot,
            planType: "Max",
            providerSnapshots: [grokSnapshot, codexSnapshot],
            fetchedAt: fetchedAt
        )

        #if os(macOS)
        let viewModel = UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        #expect(viewModel.availableProviders == [.codex, .claude])
        #expect(viewModel.availableProviderSnapshots.map(\.provider) == [.codex, .claude])
        #expect(viewModel.usageSnapshot(for: .claude)?.planName == "Max")
        #expect(viewModel.usageSnapshot(for: .claude)?.windows.map(\.windowType) == [.session, .opus])
    }

    @Test @MainActor func availableProvidersSortByMostRecentLocalUse() async {
        let testDefaults = TestUserDefaults()
        let fetchedAt = Date()
        let claudeSnapshot = ProviderUsageSnapshot(
            provider: .claude,
            windows: [
                UsageWindow(
                    utilization: 12,
                    resetsAt: fetchedAt.addingTimeInterval(3_600),
                    windowType: .session
                ),
            ],
            planName: "Max",
            fetchedAt: fetchedAt,
            lastUsedAt: fetchedAt.addingTimeInterval(-7_200)
        )
        let grokSnapshot = ProviderUsageSnapshot(
            provider: .grok,
            windows: [
                UsageWindow(
                    utilization: 56,
                    resetsAt: fetchedAt.addingTimeInterval(10_800),
                    windowID: "grok.total",
                    displayName: "Total usage",
                    totalDuration: 30 * 24 * 3_600
                ),
            ],
            planName: "Pro",
            fetchedAt: fetchedAt,
            lastUsedAt: fetchedAt.addingTimeInterval(-60)
        )
        let codexSnapshot = ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                UsageWindow(
                    utilization: 78,
                    resetsAt: fetchedAt.addingTimeInterval(14_400),
                    windowType: .codexFiveHour
                ),
            ],
            planName: "Plus",
            fetchedAt: fetchedAt,
            lastUsedAt: fetchedAt.addingTimeInterval(-3_600)
        )
        UsageSnapshotStore(defaults: testDefaults.defaults).save(
            snapshot: nil,
            planType: "Max",
            providerSnapshots: [claudeSnapshot, grokSnapshot, codexSnapshot],
            fetchedAt: fetchedAt
        )

        #if os(macOS)
        let viewModel = UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        #expect(viewModel.availableProviders == [.codex, .claude])
        #if os(macOS)
        #expect(viewModel.menuBarProviders == [.codex, .claude])
        #endif
        #expect(viewModel.availableProviderSnapshots.map(\.lastUsedAt) == [
            codexSnapshot.lastUsedAt,
            claudeSnapshot.lastUsedAt,
        ])
    }

    @Test @MainActor func cacheLoadBridgesClaudeOnlySnapshotIntoProviderUsage() async {
        let testDefaults = TestUserDefaults()
        let fetchedAt = Date()
        let claudeSnapshot = UsageSnapshot(
            session: UsageWindow(
                utilization: 12,
                resetsAt: fetchedAt.addingTimeInterval(3_600),
                windowType: .session
            ),
            opus: UsageWindow(
                utilization: 34,
                resetsAt: fetchedAt.addingTimeInterval(7_200),
                windowType: .opus
            ),
            sonnet: nil,
            fetchedAt: fetchedAt
        )
        UsageSnapshotStore(defaults: testDefaults.defaults).save(
            snapshot: claudeSnapshot,
            planType: "Max",
            providerSnapshots: [],
            fetchedAt: fetchedAt
        )

        #if os(macOS)
        let viewModel = UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        let bridged = viewModel.providerUsage[.claude]
        #expect(bridged?.provider == .claude)
        #expect(bridged?.planName == "Max")
        #expect(bridged?.windows.map(\.windowType) == [.session, .opus])
        #expect(bridged?.windows.map(\.utilization) == [12, 34])
        #expect(bridged?.fetchedAt == fetchedAt)
        #expect(viewModel.usageSnapshot(for: .claude)?.planName == "Max")
    }

    @Test @MainActor func loadsRefreshIntervalFromUserDefaults() async {
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set("1min", forKey: "refreshInterval")

        #if os(macOS)
        let mockCredentials = MockCredentialProvider()
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        #expect(viewModel.refreshInterval == .oneMinute)
    }

    /// Codex sends no list of weekly resets, as every one of its resets refills the weekly limit.
    @Test @MainActor func codexPageSaysHowMuchWillBeUsedWhenAResetExpires() throws {
        let now = Date()
        func days(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
        func note(expiresInDays: [Double], hasWeeklyLimit: Bool = true, fetchedAt: Date = now) throws -> String? {
            let modelLimit = UsageWindow(
                utilization: 80, resetsAt: days(3), windowID: "codex.model.spark.weekly",
                displayName: "Spark weekly limit", totalDuration: 7 * 86_400
            )
            // Four of seven days in.
            let weekly = UsageWindow(utilization: 40, resetsAt: days(3), windowType: .codexWeekly)
            let testDefaults = TestUserDefaults()
            UsageSnapshotStore(defaults: testDefaults.defaults).save(
                snapshot: UsageSnapshot(
                    session: nil, opus: UsageWindow(utilization: 56, resetsAt: days(3), windowType: .opus),
                    sonnet: nil, fetchedAt: now
                ),
                planType: "Max",
                providerSnapshots: [ProviderUsageSnapshot(
                    provider: .codex,
                    windows: [modelLimit] + (hasWeeklyLimit ? [weekly] : []),
                    rateLimitResetCredits: RateLimitResetCredits(
                        availableCount: expiresInDays.count, expirations: expiresInDays.map(days)
                    ),
                    fetchedAt: fetchedAt
                )],
                fetchedAt: now
            )
            #if os(macOS)
            let viewModel = UsageViewModel(credentialProvider: MockCredentialProvider(), defaults: testDefaults.defaults)
            #else
            let viewModel = UsageViewModel(defaults: testDefaults.defaults)
            #endif
            let usage = try #require(viewModel.usageSnapshot(for: .codex))
            let credits = try #require(ProviderDetailView.resetCredits(in: usage, now: now))
            return ProviderDetailView.resetPaceNote(credits, for: .codex, in: viewModel, now: now)
        }
        #expect(try note(expiresInDays: [1, 2]) == "At this pace, you’ll have used about 50% when this expires.")
        #expect(try note(expiresInDays: [4]) == nil, "the limit renews by itself first")
        #expect(try note(expiresInDays: [-0.1, 1]) == nil, "expired since the last refresh")
        #expect(try note(expiresInDays: []) == nil, "only the count is known")
        #expect(try note(expiresInDays: [1], hasWeeklyLimit: false) == nil)
        #expect(try note(expiresInDays: [1], fetchedAt: days(-0.5)) == nil, "the limits are out of date")
    }

    #if os(macOS)
    @Test @MainActor func claudeUsageSnapshotUsesTheUnifiedProviderRepresentation() async {
        let testDefaults = TestUserDefaults()
        let viewModel = UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            defaults: testDefaults.defaults
        )
        let session = UsageWindow(
            utilization: 42,
            resetsAt: Date().addingTimeInterval(3600),
            windowType: .session
        )
        let opus = UsageWindow(
            utilization: 18,
            resetsAt: Date().addingTimeInterval(7200),
            windowType: .opus
        )
        viewModel.snapshot = UsageSnapshot(
            session: session,
            opus: opus,
            sonnet: nil,
            fetchedAt: Date()
        )
        viewModel.planType = "Pro"

        let providerSnapshot = viewModel.usageSnapshot(for: .claude)

        #expect(providerSnapshot?.provider == .claude)
        #expect(providerSnapshot?.planName == "Pro")
        #expect(providerSnapshot?.windows.map(\.windowType) == [.session, .opus])
    }

    @Test @MainActor func claudeEffortOnlyDetailCountsAsProviderData() {
        let viewModel = UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            defaults: TestUserDefaults().defaults
        )
        let zeroToday = TokenUsageSummary(tokens: .zero, costUSD: 0, period: .today)
        viewModel.providerDetails[.claude] = ProviderDetail(
            today: zeroToday,
            yesterday: zeroToday,
            last30Days: TokenUsageSummary(tokens: .zero, costUSD: 0, period: .last30Days),
            byModel: [:],
            dailyCosts: [],
            effortSummaries: [
                EffortPeriodSummary(
                    period: .last30Days,
                    levels: [EffortLevelCount(level: .high, sessionCount: 2)],
                    classifiedSessionCount: 2,
                    unclassifiedSessionCount: 0
                ),
            ]
        )

        #expect(viewModel.snapshot == nil)
        #expect(viewModel.hasProviderData(.claude))
        #expect(viewModel.providersWithEffortUsage.contains(.claude))
    }
    #endif
}

@Suite("UsageViewModel Notifications")
struct UsageViewModelNotificationTests {
    @Test @MainActor func enablingNotificationsRequestsAndPersistsPermission() async {
        let testDefaults = TestUserDefaults()
        let notifications = MockNotificationService()
        await notifications.configurePermission(state: .notDetermined, grantsPermission: true)
        #if os(macOS)
        let viewModel = UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            notificationService: notifications,
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            notificationService: notifications,
            defaults: testDefaults.defaults
        )
        #endif

        await viewModel.setNotificationsEnabled(true)

        #expect(viewModel.notificationsEnabled)
        #expect(viewModel.notificationPermissionState == .authorized)
        #expect(testDefaults.defaults.bool(forKey: "notificationsEnabled"))
        #expect(await notifications.permissionRequestCount == 1)
    }

    /// The switch follows the user, and the system's permission is separate from it.
    @Test @MainActor func alertsComeBackWhenBlockedNotificationsAreAllowedAgain() async {
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set(true, forKey: "notificationsEnabled")
        let notifications = MockNotificationService()
        await notifications.configurePermission(state: .denied, grantsPermission: false)
        let viewModel = Self.viewModel(notifications, testDefaults)

        await viewModel.refreshNotificationPermissionState()
        #expect(!viewModel.notificationsEnabled)
        #expect(viewModel.notificationPermissionState == .denied)
        #expect(testDefaults.defaults.bool(forKey: "notificationsEnabled"))

        await notifications.configurePermission(state: .authorized, grantsPermission: true)
        await viewModel.refreshNotificationPermissionState()
        #expect(viewModel.notificationsEnabled)
        #expect(await notifications.resetArmCount == 1)
    }

    @Test @MainActor func refusingThePromptKeepsTheChoiceForWhenItIsAllowed() async {
        let testDefaults = TestUserDefaults()
        let notifications = MockNotificationService()
        await notifications.configurePermission(state: .notDetermined, grantsPermission: false, stateAfterRequest: .denied)
        let viewModel = Self.viewModel(notifications, testDefaults)

        await viewModel.setNotificationsEnabled(true)
        #expect(await notifications.permissionRequestCount == 1)
        #expect(!viewModel.notificationsEnabled)

        await notifications.configurePermission(state: .authorized, grantsPermission: true)
        await viewModel.refreshNotificationPermissionState()
        #expect(viewModel.notificationsEnabled)

        // Turned off in the app, it stays off whatever the system allows.
        await viewModel.setNotificationsEnabled(false)
        await viewModel.refreshNotificationPermissionState()
        #expect(!viewModel.notificationsEnabled)
        #expect(!testDefaults.defaults.bool(forKey: "notificationsEnabled"))
    }

    @Test @MainActor func aPromptWithoutAnAnswerLeavesAlertsOff() async {
        let testDefaults = TestUserDefaults()
        let notifications = MockNotificationService()
        await notifications.configurePermission(state: .notDetermined, grantsPermission: false)
        let viewModel = Self.viewModel(notifications, testDefaults)

        await viewModel.setNotificationsEnabled(true)
        #expect(!viewModel.notificationsEnabled)
        #expect(!testDefaults.defaults.bool(forKey: "notificationsEnabled"))
    }

    /// The system can forget its answer, and only turning the switch on asks again.
    @Test @MainActor func theSwitchTurnsOffWhenTheSystemHasNoAnswer() async {
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set(true, forKey: "notificationsEnabled")
        let notifications = MockNotificationService()
        await notifications.configurePermission(state: .notDetermined, grantsPermission: false)
        let viewModel = Self.viewModel(notifications, testDefaults)

        await viewModel.refreshNotificationPermissionState()
        #expect(!viewModel.notificationsEnabled)
        #expect(!testDefaults.defaults.bool(forKey: "notificationsEnabled"))
    }

    #if os(macOS)
    /// The Mac shares an unchanged reading again once an estimate it shared has passed.
    @Test @MainActor func nextRunOutSkipsEstimatesThatHavePassed() throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        // Session limits read halfway through their 5 hours: 60% runs out in 100 minutes, 80% in 37.5.
        func codex(_ utilization: Double) -> ProviderUsageSnapshot {
            ProviderUsageSnapshot(
                provider: .codex,
                windows: [UsageWindow(utilization: utilization, resetsAt: start.addingTimeInterval(9_000), windowType: .codexFiveHour)],
                fetchedAt: start
            )
        }
        func minutes(_ snapshots: [ProviderUsageSnapshot], after: Double) -> Double? {
            UsageViewModel.nextRunOut(in: snapshots, now: start.addingTimeInterval(after * 60))
                .map { $0.timeIntervalSince(start) / 60 }
        }
        #expect(try abs(#require(minutes([codex(60), codex(80)], after: 0)) - 37.5) < 0.01)
        #expect(try abs(#require(minutes([codex(60), codex(80)], after: 40)) - 100) < 0.01)
        #expect(minutes([codex(80)], after: 40) == nil)
        #expect(minutes([codex(40)], after: 0) == nil, "lasts to the reset")
    }
    #endif

    @MainActor private static func viewModel(
        _ notifications: MockNotificationService, _ testDefaults: TestUserDefaults
    ) -> UsageViewModel {
        #if os(macOS)
        UsageViewModel(
            credentialProvider: MockCredentialProvider(), notificationService: notifications, defaults: testDefaults.defaults
        )
        #else
        UsageViewModel(notificationService: notifications, defaults: testDefaults.defaults)
        #endif
    }

    @Test @MainActor func alertChoicesPersistAndRearmResetAlerts() async {
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set(true, forKey: "notificationsEnabled")
        let notifications = MockNotificationService()
        #if os(macOS)
        let viewModel = UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            notificationService: notifications,
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            notificationService: notifications,
            defaults: testDefaults.defaults
        )
        #endif

        await viewModel.setAlertLevel(.from75, for: "opus", of: .claude)
        #expect(await notifications.resetArmCount == 1)
        viewModel.setNotifyExtraUsage(false)

        // Each change keeps the others.
        let saved = NotificationSettings.load(defaults: testDefaults.defaults)
        #expect(saved == viewModel.notificationSettings)
        #expect(saved[.claude, "opus"] == .from75)
        #expect(saved[.codex, "codexWeekly"] == .from25)
        #expect(!saved.notifyExtraUsage)
        #expect(saved.notifyOnReset)
    }
}

// MARK: - ViewModel Status Calculation Tests

@Suite("UsageViewModel Status Calculations")
struct UsageViewModelStatusTests {

    @Test @MainActor func overallStatusIsOnTrackWhenNoSnapshot() async {
        let testDefaults = TestUserDefaults()
        #if os(macOS)
        let mockCredentials = MockCredentialProvider()
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        // No snapshot means on track (default state)
        #expect(viewModel.overallStatus == .onTrack)
    }

    @Test @MainActor func overallStatusReflectsWorstWindow() async {
        let testDefaults = TestUserDefaults()
        #if os(macOS)
        let mockCredentials = MockCredentialProvider()
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        // Create a snapshot with mixed statuses
        let sessionWindow = UsageWindow(
            utilization: 50.0, // On track
            resetsAt: Date().addingTimeInterval(3600),
            windowType: .session
        )
        let opusWindow = UsageWindow(
            utilization: 95.0, // Critical
            resetsAt: Date().addingTimeInterval(86400),
            windowType: .opus
        )

        viewModel.snapshot = UsageSnapshot(
            session: sessionWindow,
            opus: opusWindow,
            sonnet: nil,
            fetchedAt: Date()
        )

        #expect(viewModel.overallStatus == .critical)
    }
}

// MARK: - Offline Mode Tests

@Suite("UsageViewModel Offline Mode")
struct UsageViewModelOfflineModeTests {

    @Test @MainActor func isUsingCachedDataDefaultsToFalse() async {
        let testDefaults = TestUserDefaults()
        #if os(macOS)
        let mockCredentials = MockCredentialProvider()
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            defaults: testDefaults.defaults
        )
        #else
        let viewModel = UsageViewModel(
            defaults: testDefaults.defaults
        )
        #endif

        // With no cache, should not be using cached data initially
        #expect(viewModel.isUsingCachedData == false || viewModel.snapshot != nil)
    }
}

// MARK: - Refresh Gate Tests

#if !os(iOS)
@Suite("UsageViewModel Refresh Gate")
struct UsageViewModelRefreshGateTests {

    private func makeSnapshot() -> UsageSnapshot {
        UsageSnapshot(
            session: UsageWindow(utilization: 50, resetsAt: Date().addingTimeInterval(3600), windowType: .session),
            opus: UsageWindow(utilization: 30, resetsAt: Date().addingTimeInterval(86400), windowType: .opus),
            sonnet: nil,
            fetchedAt: Date()
        )
    }

    /// Regression: the rate-limit gate must advance when a refresh cycle RUNS, not
    /// only when the Claude fetch succeeds. This is what stops Claude's outcome from
    /// deciding whether the batch (and thus the other providers) may refresh. A
    /// failed cycle still advances the timestamp, so a non-forced refresh right after
    /// is debounced.
    @Test @MainActor func gateAdvancesEvenWhenClaudeFetchFails() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )

        // First cycle fails. The gate timestamp advances because the cycle ran.
        // (Not a 429: that starts a cooldown that even a forced refresh respects.)
        await mockAPI.setMockError(ClaudeAPIService.APIError.serverError(500))
        await viewModel.refresh(force: true)
        #expect(viewModel.snapshot == nil)

        // A non-forced refresh immediately after must be debounced by the 30s gate,
        // even though a valid snapshot is now available — proving the gate advanced
        // on the prior failed run rather than waiting for a Claude success.
        await mockAPI.setMockError(nil)
        await mockAPI.setMockSnapshot(makeSnapshot())
        await viewModel.refresh(force: false)
        #expect(viewModel.snapshot == nil)

        // A forced refresh bypasses the gate and applies the new snapshot.
        await viewModel.refresh(force: true)
        #expect(viewModel.snapshot != nil)
    }

    @Test @MainActor func forcedRefreshRespectsRateLimitCooldownAndSaysSo() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )

        await mockAPI.setMockError(ClaudeAPIService.APIError.rateLimited(retryAfter: 600))
        await viewModel.refresh(force: true)
        #expect(await mockAPI.fetchCallCount == 1)

        // The endpoint would now succeed, but the cooldown is still active: a manual
        // refresh must not call it, and must re-surface the rate-limit countdown.
        await mockAPI.setMockError(nil)
        await mockAPI.setMockSnapshot(makeSnapshot())
        viewModel.errorMessage = nil
        let outcome = await viewModel.refresh(force: true)

        #expect(outcome == .skipped)
        #expect(await mockAPI.fetchCallCount == 1)
        #expect(viewModel.snapshot == nil)
        #expect(viewModel.errorMessage?.hasPrefix("Rate limited. Try again in") == true)
    }

    @Test @MainActor func refreshIfStaleSkipsRecentDataButForcedRefreshStillFetches() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        await mockAPI.setMockSnapshot(makeSnapshot())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )

        await viewModel.refreshIfStale()
        #expect(await mockAPI.fetchCallCount == 1)

        await viewModel.refreshIfStale()
        #expect(await mockAPI.fetchCallCount == 1)

        await viewModel.refresh(force: true)
        #expect(await mockAPI.fetchCallCount == 2)
    }

    /// Regression: a rate-limit cooldown belongs to the provider that was throttled.
    /// Claude returning 429 must not stop other providers from refreshing, and a
    /// throttled provider must skip only its own fetch. The second view model shares
    /// persisted defaults, so it sees the cooldowns after a relaunch.
    @Test @MainActor func rateLimitCooldownOnlySkipsThrottledProvider() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let codex = MockProviderUsageService(provider: .codex)
        let services: [Provider: any ProviderUsageServiceProtocol] = [.codex: codex]

        await mockAPI.setMockError(ClaudeAPIService.APIError.rateLimited(retryAfter: 3600))
        let first = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            providerUsageServices: services,
            defaults: testDefaults.defaults
        )
        await first.refresh(force: true)
        #expect(await mockAPI.fetchCallCount == 1)
        #expect(await codex.fetchCount == 1)

        let relaunched = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            providerUsageServices: services,
            defaults: testDefaults.defaults
        )
        // Manual refresh: cooldowns apply to it too, but only to throttled providers.
        await relaunched.refresh(force: true)
        #expect(await mockAPI.fetchCallCount == 1, "Claude is cooling down")
        #expect(await codex.fetchCount == 2, "Codex is not throttled and must still refresh")
        #expect(relaunched.usageSnapshot(for: .codex) != nil)
    }

    /// Data loaded from the disk cache is only labelled Cached once it is old.
    @Test @MainActor func freshDiskCacheIsNotLabelledCached() async {
        for (age, expected) in [
            (TimeInterval(60), ProviderStatus.fresh),
            (Constants.syncFallbackThreshold + 60, ProviderStatus.cached),
        ] {
            let testDefaults = TestUserDefaults()
            let cached = UsageSnapshot(
                session: UsageWindow(utilization: 15, resetsAt: Date().addingTimeInterval(3_600), windowType: .session),
                opus: UsageWindow(utilization: 30, resetsAt: Date().addingTimeInterval(86_400), windowType: .opus),
                sonnet: nil,
                fetchedAt: Date().addingTimeInterval(-age)
            )
            UsageSnapshotStore(defaults: testDefaults.defaults).save(
                snapshot: cached,
                planType: "Max",
                fetchedAt: cached.fetchedAt
            )
            let viewModel = UsageViewModel(
                credentialProvider: MockCredentialProvider(),
                apiService: MockAPIService(),
                defaults: testDefaults.defaults
            )

            #expect(viewModel.status(for: .claude) == expected)
        }
    }

    /// Status is per provider: Claude being rate limited must not mark Codex, and a
    /// failing provider keeps its last snapshot visible.
    @Test @MainActor func statusIsReportedPerProvider() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let codex = MockProviderUsageService(provider: .codex)
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            providerUsageServices: [.codex: codex],
            defaults: testDefaults.defaults
        )

        await mockAPI.setMockSnapshot(makeSnapshot())
        await viewModel.refresh(force: true)
        #expect(viewModel.status(for: .claude) == .fresh)
        #expect(viewModel.status(for: .codex) == .fresh)

        await mockAPI.setMockError(ClaudeAPIService.APIError.rateLimited(retryAfter: 3600))
        await viewModel.refresh(force: true)

        guard case .rateLimited = viewModel.status(for: .claude) else {
            Issue.record("Claude should be rate limited, got \(viewModel.status(for: .claude))")
            return
        }
        #expect(viewModel.status(for: .codex) == .fresh)

        await codex.setError(CodexUsageService.CodexError.unauthorized)
        await viewModel.refresh(force: true)

        #expect(
            viewModel.status(for: .codex)
                == .failed(message: CodexUsageService.CodexError.unauthorized.localizedDescription)
        )
        #expect(viewModel.usageSnapshot(for: .codex) != nil, "a failing provider keeps its last snapshot")
    }

    /// Regression: a fresh Codex fetch made the footer read "Updated 4 min ago" while
    /// Claude's card still showed data from hours earlier.
    @Test @MainActor func displayedFetchDateFollowsTheStaleProvider() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let codex = MockProviderUsageService(provider: .codex)
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            providerUsageServices: [.codex: codex],
            defaults: testDefaults.defaults
        )

        let claudeFetchedAt = Date().addingTimeInterval(-3600)
        await mockAPI.setMockSnapshot(UsageSnapshot(
            session: UsageWindow(utilization: 50, resetsAt: Date().addingTimeInterval(3600), windowType: .session),
            opus: UsageWindow(utilization: 30, resetsAt: Date().addingTimeInterval(86400), windowType: .opus),
            sonnet: nil,
            fetchedAt: claudeFetchedAt
        ))
        await viewModel.refresh(force: true)
        let newest = viewModel.availableProviderSnapshots.map(\.fetchedAt).max()
        #expect(viewModel.displayedFetchDate() == newest, "all fresh: newest fetch")

        await mockAPI.setMockError(CredentialError.expired())
        await viewModel.refresh(force: true)
        #expect(viewModel.status(for: .codex) == .fresh)
        #expect(viewModel.displayedFetchDate() == claudeFetchedAt, "Claude failing: its older fetch")
        #expect(viewModel.status(for: .claude) == .tokenExpired)

        await mockAPI.setMockError(ClaudeAPIService.APIError.unauthorized)
        await viewModel.refresh(force: true)
        #expect(viewModel.isClaudeTokenExpired == false, "a later, different failure is not an expired token")
    }

    /// The token can lapse while an earlier outage is still open, because only a successful
    /// fetch closes one. A new outage after that is still reported.
    @Test @MainActor func expiredTokenOutranksAnEarlierOutage() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )

        await mockAPI.setMockError(ClaudeAPIService.APIError.serviceUnavailable)
        await viewModel.refresh(force: true)
        #expect(viewModel.status(for: .claude) == .serviceDown)

        await mockAPI.setMockError(CredentialError.expired())
        await viewModel.refresh(force: true)
        #expect(viewModel.activeClaudeIncident != nil, "an expired token says nothing about the outage")
        #expect(viewModel.status(for: .claude) == .tokenExpired)

        await mockAPI.setMockError(ClaudeAPIService.APIError.serviceUnavailable)
        await viewModel.refresh(force: true)
        #expect(viewModel.status(for: .claude) == .serviceDown)
    }
}

private actor MockProviderUsageService: ProviderUsageServiceProtocol {
    let provider: Provider
    private(set) var fetchCount = 0
    private var error: Error?

    init(provider: Provider) {
        self.provider = provider
    }

    func setError(_ error: Error?) {
        self.error = error
    }

    func fetchSnapshot() async throws -> ProviderUsageSnapshot? {
        fetchCount += 1
        if let error { throw error }
        return ProviderUsageSnapshot(
            provider: provider,
            windows: [UsageWindow(utilization: 40, resetsAt: Date().addingTimeInterval(3600), windowType: .session)],
            fetchedAt: Date()
        )
    }
}

// MARK: - No Usage Data Tests

@Suite("UsageViewModel No Usage Data")
struct UsageViewModelNoUsageDataTests {

    private func makeSnapshot(resetsAt: Date) -> UsageSnapshot {
        UsageSnapshot(
            session: UsageWindow(utilization: 50, resetsAt: resetsAt, windowType: .session),
            opus: UsageWindow(utilization: 30, resetsAt: resetsAt, windowType: .opus),
            sonnet: nil,
            fetchedAt: Date()
        )
    }

    /// Regression: after a usage-window reset with no prompt sent, the API
    /// returns no usage data (404/empty). The ViewModel must drop the stale
    /// cached snapshot and show "No usage data" — not hold onto pre-reset
    /// percentages.
    @Test @MainActor func noUsageDataErrorDropsStaleSnapshot() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )

        // Seed a cached snapshot, then have the next fetch report no usage data.
        await mockAPI.setMockSnapshot(makeSnapshot(resetsAt: Date().addingTimeInterval(3600)))
        await viewModel.refresh(force: true)
        #expect(viewModel.snapshot != nil)
        #expect(viewModel.isNoUsageData == false)

        await mockAPI.setMockError(ClaudeAPIService.APIError.noUsageData)
        await mockAPI.setMockSnapshot(nil)
        await viewModel.refresh(force: true)

        #expect(viewModel.snapshot == nil, "stale cached snapshot should be dropped")
        #expect(viewModel.providerUsage[.claude] == nil, "dual-written Claude snapshot should be dropped")
        #expect(viewModel.isNoUsageData == true)
        #expect(viewModel.availableProviders.isEmpty, "empty state must not invent a Claude row")
        #expect(viewModel.isUsingCachedData == false)
        #expect(viewModel.errorMessage == nil, "noUsageData is not an error message")
    }

    /// Safety net: any API error (not just noUsageData) with an all-expired
    /// cached snapshot should also drop the stale data and show "No usage data".
    @Test @MainActor func staleExpiredCacheDroppedOnAnyError() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )

        // Seed a snapshot whose windows all expired in the past.
        let stale = makeSnapshot(resetsAt: Date().addingTimeInterval(-3600))
        await mockAPI.setMockSnapshot(stale)
        await viewModel.refresh(force: true)
        #expect(viewModel.snapshot != nil)

        // Any non-noUsageData error with expired cache → no usage data state.
        await mockAPI.setMockError(ClaudeAPIService.APIError.invalidResponse)
        await mockAPI.setMockSnapshot(nil)
        await viewModel.refresh(force: true)

        #expect(viewModel.snapshot == nil, "expired cached snapshot should be dropped")
        #expect(viewModel.providerUsage[.claude] == nil, "dual-written Claude snapshot should be dropped")
        #expect(viewModel.isNoUsageData == true)
        #expect(viewModel.isUsingCachedData == false)
    }

    /// The empty state would hide why the limits stopped, and how to resume them.
    @Test @MainActor func expiredTokenStaysExplainedAfterStaleCacheIsDropped() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )
        await mockAPI.setMockSnapshot(makeSnapshot(resetsAt: Date().addingTimeInterval(-3600)))
        await viewModel.refresh(force: true)

        await mockAPI.setMockError(CredentialError.expired())
        await viewModel.refresh(force: true)

        #expect(viewModel.snapshot == nil, "expired cached snapshot should be dropped")
        #expect(viewModel.providerUsage[.claude] == nil, "dual-written Claude snapshot should be dropped")
        #expect(viewModel.isUsingCachedData == false)
        #expect(viewModel.isNoUsageData == false)
        #expect(viewModel.status(for: .claude) == .tokenExpired)
        #expect(viewModel.errorMessage == CredentialError.expired().localizedDescription)
    }

    /// No regression: a non-expired cached snapshot is kept on API error, and a
    /// successful fetch clears the no-usage-data flag.
    @Test @MainActor func freshCacheKeptOnErrorAndSuccessClearsFlag() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )

        // Fresh (unexpired) cache.
        let fresh = makeSnapshot(resetsAt: Date().addingTimeInterval(3600))
        await mockAPI.setMockSnapshot(fresh)
        await viewModel.refresh(force: true)
        #expect(viewModel.snapshot != nil)
        #expect(viewModel.isNoUsageData == false)

        // A transient error keeps the fresh cache (existing behavior).
        await mockAPI.setMockError(ClaudeAPIService.APIError.invalidResponse)
        await mockAPI.setMockSnapshot(nil)
        await viewModel.refresh(force: true)
        #expect(viewModel.snapshot != nil, "fresh cache should be kept on error")
        #expect(viewModel.isUsingCachedData == true)
        #expect(viewModel.isNoUsageData == false)

        // A successful fetch clears any no-usage-data flag.
        await mockAPI.setMockError(nil)
        await mockAPI.setMockSnapshot(fresh)
        await viewModel.refresh(force: true)
        #expect(viewModel.isNoUsageData == false)
        #expect(viewModel.isUsingCachedData == false)
    }

    @Test @MainActor func successfulClaudeRefreshDualWritesProviderUsage() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )

        let snapshot = makeSnapshot(resetsAt: Date().addingTimeInterval(3600))
        await mockAPI.setMockSnapshot(snapshot)
        await viewModel.refresh(force: true)

        let written = viewModel.providerUsage[.claude]
        #expect(written?.provider == .claude)
        #expect(written?.planName == "Pro")
        #expect(written?.windows.map(\.windowType) == [.session, .opus])
        #expect(written?.windows.map(\.utilization) == [snapshot.session?.utilization, snapshot.opus.utilization].compactMap { $0 })
        #expect(written?.fetchedAt == snapshot.fetchedAt)
        #expect(viewModel.usageSnapshot(for: .claude)?.planName == "Pro")
        #expect(viewModel.snapshot != nil)
    }

    @Test @MainActor func failedUsageFetchOverlaysLivePlanOnCachedClaudeSnapshot() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(credentials: MockCredentialProvider.validCredentials())
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )

        let snapshot = makeSnapshot(resetsAt: Date().addingTimeInterval(3600))
        await mockAPI.setMockSnapshot(snapshot)
        await viewModel.refresh(force: true)
        #expect(viewModel.usageSnapshot(for: .claude)?.planName == "Pro")

        await mockCredentials.configure(
            credentials: MockCredentialProvider.validCredentials(subscriptionType: "max")
        )
        await mockAPI.setMockError(ClaudeAPIService.APIError.invalidResponse)
        await mockAPI.setMockSnapshot(nil)
        await viewModel.refresh(force: true)

        #expect(viewModel.planType == "Max")
        #expect(viewModel.usageSnapshot(for: .claude)?.planName == "Max")
        #expect(viewModel.providerUsage[.claude]?.planName == "Pro")
        #expect(viewModel.snapshot != nil)
        #expect(viewModel.isUsingCachedData == true)
    }

    @Test @MainActor func claudePlanNameComesFromProfileAndIsCached() async {
        let testDefaults = TestUserDefaults()
        let mockAPI = MockAPIService()
        let mockCredentials = MockCredentialProvider()
        await mockCredentials.configure(
            credentials: MockCredentialProvider.validCredentials(subscriptionType: "max")
        )
        let viewModel = UsageViewModel(
            credentialProvider: mockCredentials,
            apiService: mockAPI,
            defaults: testDefaults.defaults
        )
        await mockAPI.setMockSnapshot(makeSnapshot(resetsAt: Date().addingTimeInterval(3600)))
        await mockAPI.setMockPlanDisplayName("Ultra")

        await viewModel.refresh(force: true)
        #expect(viewModel.usageSnapshot(for: .claude)?.planName == "Ultra")

        // Within the day the cached name is reused without another profile request.
        await mockAPI.setMockPlanDisplayName("Changed")
        await viewModel.refresh(force: true)
        #expect(viewModel.planType == "Ultra")
        #expect(await mockAPI.planFetchCallCount == 1)

        // A different Keychain plan refetches straight away.
        await mockCredentials.configure(
            credentials: MockCredentialProvider.validCredentials(subscriptionType: "pro")
        )
        await mockAPI.setMockPlanDisplayName(nil)
        await viewModel.refresh(force: true)
        #expect(viewModel.planType == "Pro")
        #expect(await mockAPI.planFetchCallCount == 2)
    }
}
#endif

@Suite("RefreshFrequency")
struct RefreshFrequencyTests {

    @Test @MainActor func oneMinuteInterval() {
        let freq = RefreshFrequency.oneMinute
        #expect(freq.timeInterval == 60)
        #expect(freq.rawValue == "1min")
    }

    @Test @MainActor func twoMinutesInterval() {
        let freq = RefreshFrequency.twoMinutes
        #expect(freq.timeInterval == 120)
        #expect(freq.rawValue == "2min")
    }

    @Test @MainActor func fiveMinutesInterval() {
        let freq = RefreshFrequency.fiveMinutes
        #expect(freq.timeInterval == 300)
        #expect(freq.rawValue == "5min")
    }

    @Test @MainActor func fifteenMinutesInterval() {
        let freq = RefreshFrequency.fifteenMinutes
        #expect(freq.timeInterval == 900)
        #expect(freq.rawValue == "15min")
    }

    @Test @MainActor func manualHasNoInterval() {
        let freq = RefreshFrequency.manual
        #expect(freq.timeInterval == nil)
        #expect(freq.rawValue == "manual")
    }

    @Test @MainActor func initializesFromRawValue() {
        #expect(RefreshFrequency(rawValue: "1min") == .oneMinute)
        #expect(RefreshFrequency(rawValue: "2min") == .twoMinutes)
        #expect(RefreshFrequency(rawValue: "5min") == .fiveMinutes)
        #expect(RefreshFrequency(rawValue: "15min") == .fifteenMinutes)
        #expect(RefreshFrequency(rawValue: "manual") == .manual)
        #expect(RefreshFrequency(rawValue: "invalid") == nil)
    }

    @Test @MainActor func allCasesContainsAllFrequencies() {
        let allCases = RefreshFrequency.allCases
        #expect(allCases.contains(.oneMinute))
        #expect(allCases.contains(.twoMinutes))
        #expect(allCases.contains(.fiveMinutes))
        #expect(allCases.contains(.fifteenMinutes))
        #expect(allCases.contains(.manual))
    }
}

// MARK: - Usage Calculations Tests

@Suite("UsageCalculations")
struct UsageCalculationsTests {

    @Test @MainActor func overallStatusFromNilSnapshot() {
        let status = UsageCalculations.overallStatus(from: nil)
        #expect(status == .onTrack)
    }

    @Test @MainActor func overallStatusTakesWorstCase() {
        // Use future reset dates so status calculation runs fully
        let futureReset = Date().addingTimeInterval(3600) // 1 hour from now

        let sessionOnTrack = UsageWindow(
            utilization: 30.0,
            resetsAt: futureReset,
            windowType: .session
        )
        let opusWarning = UsageWindow(
            utilization: 80.0,
            resetsAt: futureReset,
            windowType: .opus
        )
        let sonnetCritical = UsageWindow(
            utilization: 95.0,
            resetsAt: futureReset,
            windowType: .sonnet
        )

        let snapshot = UsageSnapshot(
            session: sessionOnTrack,
            opus: opusWarning,
            sonnet: sonnetCritical,
            fetchedAt: Date()
        )

        let status = UsageCalculations.overallStatus(from: snapshot)
        #expect(status == .critical)
    }

    @Test @MainActor func overallStatusWithAllOnTrack() {
        // Use future reset dates so status calculation runs fully
        let futureReset = Date().addingTimeInterval(3600)

        let session = UsageWindow(utilization: 20.0, resetsAt: futureReset, windowType: .session)
        let opus = UsageWindow(utilization: 30.0, resetsAt: futureReset, windowType: .opus)

        let snapshot = UsageSnapshot(
            session: session,
            opus: opus,
            sonnet: nil,
            fetchedAt: Date()
        )

        let status = UsageCalculations.overallStatus(from: snapshot)
        #expect(status == .onTrack)
    }
}

// MARK: - Verified Continuity Sync Tests

#if os(macOS)
@Suite("UsageViewModel verified continuity sync")
struct UsageViewModelVerifiedContinuitySyncTests {
    @Test @MainActor func localSnapshotAloneDoesNotClaimAConnection() {
        let viewModel = makeViewModel(syncService: MockUsageSyncService())
        viewModel.snapshot = Self.snapshot()

        #expect(viewModel.appConnectionStatus == .waitingForDevices(message: nil))
        #expect(viewModel.continuityNetworkStatus.mac == .waiting(lastSeenAt: nil))
        #expect(viewModel.continuityNetworkStatus.iPhone == .unavailable)
        #expect(viewModel.continuityNetworkStatus.iPad == .unavailable)
    }

    @Test @MainActor func matchingIPhoneReceiptVerifiesOnlyIPhone() async {
        let acknowledgedAt = Date()
        let syncService = MockUsageSyncService()
        await syncService.configurePublication(generation: "current")
        await syncService.configureReceipts([
            .iPhone: ContinuityReceipt(
                device: .iPhone,
                syncGeneration: "current",
                acknowledgedAt: acknowledgedAt
            ),
        ])
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()

        await viewModel.refreshContinuitySync()

        #expect(viewModel.appConnectionStatus == .linked(lastUpdatedText: nil))
        #expect(viewModel.continuityNetworkStatus.iPhone == .connected(lastSeenAt: acknowledgedAt))
        #expect(viewModel.continuityNetworkStatus.iPad == .unavailable)
    }

    @Test @MainActor func staleReceiptDoesNotVerifyLatestGeneration() async {
        let lastSeenAt = Date().addingTimeInterval(-3600)
        let syncService = MockUsageSyncService()
        await syncService.configurePublication(generation: "current")
        await syncService.configureReceipts([
            .iPhone: ContinuityReceipt(
                device: .iPhone,
                syncGeneration: "previous",
                acknowledgedAt: lastSeenAt
            ),
        ])
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()

        await viewModel.refreshContinuitySync()

        #expect(viewModel.appConnectionStatus == .waitingForDevices(message: nil))
        #expect(viewModel.continuityNetworkStatus.iPhone == .waiting(lastSeenAt: lastSeenAt))
    }

    @Test @MainActor func publishFailureIsVisibleAndDoesNotTurnGreen() async {
        let syncService = MockUsageSyncService()
        await syncService.configurePublishError(
            .recordOperationFailed(recordName: "latest", message: "schema unavailable")
        )
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()

        await viewModel.refreshContinuitySync()

        #expect(viewModel.publishedSyncGeneration == nil)
        #expect(viewModel.continuitySyncErrorMessage?.contains("schema unavailable") == true)
        guard case .needsSetup = viewModel.appConnectionStatus else {
            Issue.record("Expected a visible continuity setup error")
            return
        }
        #expect(viewModel.continuityNetworkStatus.mac == .unavailable)
    }

    @Test @MainActor func receiptCheckFailureKeepsUploadTruthfulButUnverified() async {
        let syncService = MockUsageSyncService()
        await syncService.configurePublication(generation: "current")
        await syncService.configureReceiptError(
            .recordOperationFailed(recordName: "ContinuityReceipt", message: "not authenticated")
        )
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()

        await viewModel.refreshContinuitySync()

        #expect(viewModel.publishedSyncGeneration == "current")
        #expect(viewModel.continuitySyncErrorMessage?.contains("could not verify") == true)
        guard case .waitingForDevices = viewModel.appConnectionStatus else {
            Issue.record("Expected an uploaded but unverified state")
            return
        }
        #expect(viewModel.continuityNetworkStatus.mac == .connected(lastSeenAt: viewModel.snapshot?.fetchedAt))
    }

    @Test @MainActor func successfulRetryClearsPreviousPublishError() async {
        let syncService = MockUsageSyncService()
        await syncService.configurePublishError(
            .recordOperationFailed(recordName: "latest", message: "temporary")
        )
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()
        await viewModel.refreshContinuitySync()
        #expect(viewModel.continuitySyncErrorMessage != nil)

        await syncService.configurePublishError(nil)
        await syncService.configurePublication(generation: "recovered")
        await viewModel.refreshContinuitySync()

        #expect(viewModel.publishedSyncGeneration == "recovered")
        #expect(viewModel.continuitySyncErrorMessage == nil)
    }

    @Test @MainActor func effortOnlyLocalUsagePublishesThroughProviderSnapshots() async throws {
        let syncService = MockUsageSyncService()
        let viewModel = makeViewModel(syncService: syncService)
        let summary = EffortPeriodSummary(
            period: .last30Days,
            levels: [EffortLevelCount(level: .xhigh, sessionCount: 3)],
            classifiedSessionCount: 3,
            unclassifiedSessionCount: 1
        )
        let zeroToday = TokenUsageSummary(tokens: .zero, costUSD: 0, period: .today)
        viewModel.providerDetails[.codex] = ProviderDetail(
            today: zeroToday,
            yesterday: zeroToday,
            last30Days: TokenUsageSummary(tokens: .zero, costUSD: 0, period: .last30Days),
            byModel: [:],
            dailyCosts: [],
            effortSummaries: [summary]
        )

        await viewModel.refreshContinuitySync()

        let publishedSnapshots = await syncService.lastPublishedProviderSnapshots()
        let published = try #require(publishedSnapshots)
        let codex = try #require(published.first { $0.provider == .codex })
        #expect(codex.windows.isEmpty)
        #expect(codex.effortSummaries == [summary])
    }

    @Test @MainActor func receiptForAnotherMacsNewerPublishStillVerifies() async {
        let acknowledgedAt = Date().addingTimeInterval(60)
        let syncService = MockUsageSyncService()
        await syncService.configurePublication(generation: "this-mac")
        await syncService.configureReceipts([
            .iPhone: ContinuityReceipt(
                device: .iPhone,
                syncGeneration: "other-mac",
                acknowledgedAt: acknowledgedAt
            ),
        ])
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()

        await viewModel.refreshContinuitySync()

        #expect(viewModel.continuityNetworkStatus.iPhone == .connected(lastSeenAt: acknowledgedAt))
    }

    @Test @MainActor func localUsageIsSharedAndCombinedWithOtherMacs() async throws {
        let syncService = MockUsageSyncService()
        await syncService.configureLedgers([
            Self.remoteLedger(deviceID: "other", name: "Studio", todayCost: 3, monthCost: 5),
        ])
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()
        viewModel.providerDetails[.claude] = Self.detail(todayCost: 2, monthCost: 10)

        await viewModel.refreshContinuitySync()

        let published = try #require(await syncService.publishedLedgers().last)
        #expect(published.deviceID == viewModel.localDeviceID)
        #expect(published.provider(.claude)?.today.costUSD == 2)
        #expect(viewModel.showsUsageSourcePicker)
        #expect(viewModel.usageSourceOptions.map(\.title) == ["All Macs", "This Mac", "Studio"])

        #expect(viewModel.providerDetail(for: .claude)?.today.costUSD == 5)
        #expect(viewModel.providerDetail(for: .claude)?.last30Days.costUSD == 15)

        viewModel.usageSource = .mac(id: viewModel.localDeviceID)
        #expect(viewModel.providerDetail(for: .claude)?.today.costUSD == 2)

        viewModel.usageSource = .mac(id: "other")
        #expect(viewModel.providerDetail(for: .claude)?.today.costUSD == 3)

        // A Mac that stopped publishing falls back to every Mac.
        viewModel.usageSource = .mac(id: "gone")
        #expect(viewModel.effectiveUsageSource == .allMacs)
        #expect(viewModel.providerDetail(for: .claude)?.today.costUSD == 5)
    }

    @Test @MainActor func effortFollowsTheUsageSource() async {
        let syncService = MockUsageSyncService()
        await syncService.configureLedgers([
            Self.remoteLedger(deviceID: "other", name: "Studio", todayCost: 3, monthCost: 5, highSessions: 4),
        ])
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()
        viewModel.providerDetails[.claude] = Self.detail(todayCost: 2, monthCost: 10, highSessions: 1)

        await viewModel.refreshContinuitySync()

        #expect(viewModel.effortSummary(for: .claude, period: .last30Days)?.sessionCount(for: .high) == 5)
        #expect(viewModel.effortSummaries(for: .claude).map(\.period) == [.last30Days])

        viewModel.usageSource = .mac(id: viewModel.localDeviceID)
        #expect(viewModel.effortSummary(for: .claude, period: .last30Days)?.sessionCount(for: .high) == 1)

        viewModel.usageSource = .mac(id: "other")
        #expect(viewModel.effortSummary(for: .claude, period: .last30Days)?.sessionCount(for: .high) == 4)
    }

    @Test @MainActor func removingAnotherMacDropsItsUsage() async throws {
        let syncService = MockUsageSyncService()
        await syncService.configureLedgers([
            Self.remoteLedger(deviceID: "other", name: "Studio", todayCost: 3, monthCost: 5),
        ])
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()
        viewModel.providerDetails[.claude] = Self.detail(todayCost: 2, monthCost: 10)
        await viewModel.refreshContinuitySync()

        // This Mac republishes on every refresh, so only other Macs are removable.
        let other = try #require(viewModel.removableDeviceLedgers.first)
        #expect(viewModel.removableDeviceLedgers.map(\.deviceID) == ["other"])

        await viewModel.removeDevice(other)

        #expect(viewModel.removableDeviceLedgers.isEmpty)
        #expect(!viewModel.showsUsageSourcePicker)
        #expect(viewModel.providerDetail(for: .claude)?.today.costUSD == 2)
        #expect(await syncService.fetchDeviceLedgers().map(\.deviceID) == [viewModel.localDeviceID])
        #expect(viewModel.deviceRemovalErrorMessage == nil)
    }

    @Test @MainActor func olderMacIsAskedToUpdateOnlyForTheFeaturesItIncludes() async {
        let syncService = MockUsageSyncService()
        let studio = Self.remoteLedger(deviceID: "studio", name: "Studio", todayCost: 3, monthCost: 5)
        let air = DeviceUsageLedger(
            deviceID: "air",
            deviceName: "MacBook Air",
            anchorDay: studio.anchorDay,
            publishedAt: studio.publishedAt,
            providers: studio.providers,
            featureLevel: 0
        )
        await syncService.configureLedgers([studio, air])
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()
        viewModel.providerDetails[.claude] = Self.detail(todayCost: 2, monthCost: 10)
        await viewModel.refreshContinuitySync()

        #expect(viewModel.macsNeedingUpdate(for: .spend).map(\.deviceID) == ["air"])
        #expect(viewModel.anyMacNeedsUpdate)
        // An older Mac's usage still counts; the note only says some may be missing.
        #expect(viewModel.providerDetail(for: .claude)?.today.costUSD == 8)

        viewModel.usageSource = .mac(id: "studio")
        #expect(viewModel.macsNeedingUpdate(for: .spend).isEmpty)

        // This Mac is never asked, even if its ledger carries an older level.
        let local = DeviceUsageLedger(
            deviceID: viewModel.localDeviceID,
            deviceName: "This Mac",
            anchorDay: air.anchorDay,
            publishedAt: air.publishedAt,
            providers: [],
            featureLevel: 0
        )
        #expect(viewModel.featuresNeedingUpdate(on: local).isEmpty)

        let aWeekLater = air.publishedAt.addingTimeInterval(8 * 24 * 60 * 60)
        #expect(viewModel.featuresNeedingUpdate(on: air, now: aWeekLater).isEmpty)
    }

    @Test @MainActor func failedMacRemovalKeepsItAndExplains() async throws {
        let syncService = MockUsageSyncService()
        await syncService.configureLedgers([
            Self.remoteLedger(deviceID: "other", name: "Studio", todayCost: 3, monthCost: 5),
        ])
        await syncService.configureLedgerDeletionFailure(true)
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()
        await viewModel.refreshContinuitySync()
        let other = try #require(viewModel.removableDeviceLedgers.first)

        await viewModel.removeDevice(other)

        #expect(viewModel.removableDeviceLedgers.map(\.deviceID) == ["other"])
        #expect(viewModel.deviceRemovalErrorMessage?.contains("Studio") == true)
        #expect(viewModel.removingDeviceIDs.isEmpty)
    }

    @Test @MainActor func singleMacKeepsLocalDetailWithoutPicker() async {
        let syncService = MockUsageSyncService()
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()
        viewModel.providerDetails[.claude] = Self.detail(todayCost: 2, monthCost: 10)

        await viewModel.refreshContinuitySync()

        #expect(!viewModel.showsUsageSourcePicker)
        #expect(viewModel.providerDetail(for: .claude)?.today.costUSD == 2)
    }

    @Test @MainActor func spendTotalsFollowTheUsageSource() async {
        let syncService = MockUsageSyncService()
        await syncService.configureLedgers([
            Self.remoteLedger(deviceID: "other", name: "Studio", todayCost: 3, monthCost: 5),
        ])
        let viewModel = makeViewModel(syncService: syncService)
        viewModel.snapshot = Self.snapshot()
        viewModel.providerDetails[.claude] = Self.detail(todayCost: 2, monthCost: 10)
        viewModel.providerDetails[.codex] = Self.detail(todayCost: 1, monthCost: 4)
        // Antigravity reports no token cost, so even a detail for it stays off Spend.
        viewModel.providerDetails[.antigravity] = Self.detail(todayCost: 100, monthCost: 100)

        await viewModel.refreshContinuitySync()
        func totalSpend(for period: UsagePeriod) -> Double {
            viewModel.spendProviders.compactMap { viewModel.spendCost(for: $0, period: period) }.reduce(0, +)
        }

        #expect(viewModel.spendProviders == [.claude, .codex])
        #expect(totalSpend(for: .today) == 6)
        #expect(totalSpend(for: .last30Days) == 19)
        #expect(totalSpend(for: .last7Days) == 6)
        #expect(viewModel.spendTokens(for: .claude, period: .last7Days) == nil)
        #expect(viewModel.spendCost(for: .claude, period: .last90Days) == nil)

        viewModel.usageSource = .mac(id: viewModel.localDeviceID)
        #expect(totalSpend(for: .today) == 3)
        #expect(totalSpend(for: .last30Days) == 14)

        viewModel.usageSource = .mac(id: "other")
        #expect(viewModel.spendProviders == [.claude])
        #expect(totalSpend(for: .today) == 3)
        #expect(totalSpend(for: .last30Days) == 5)
    }

    @Test @MainActor func spendSeriesIsDatedAndSummedAcrossProviders() {
        let viewModel = makeViewModel(syncService: MockUsageSyncService())
        let tokens = TokenCount(inputTokens: 1, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0)
        func detail(_ dailyCosts: [Double]) -> ProviderDetail {
            ProviderDetail(
                today: TokenUsageSummary(tokens: tokens, costUSD: dailyCosts.last ?? 0, period: .today),
                yesterday: TokenUsageSummary(tokens: .zero, costUSD: 0, period: .today),
                last30Days: TokenUsageSummary(tokens: tokens, costUSD: dailyCosts.reduce(0, +), period: .last30Days),
                byModel: [:],
                dailyCosts: dailyCosts
            )
        }
        viewModel.providerDetails[.claude] = detail([1, 2, 3])
        viewModel.providerDetails[.codex] = detail([10, 20])
        let now = Date()
        let calendar = Calendar.current

        let series = viewModel.spendSeries(for: .last7Days, now: now, calendar: calendar)

        #expect(series.count == 7)
        #expect(series.last?.date == calendar.startOfDay(for: now))
        #expect(series.suffix(3).map(\.costUSD) == [1, 12, 23])
        #expect(series.prefix(4).allSatisfy { $0.costUSD == 0 })
        #expect(viewModel.spendSeries(for: .lastYear, now: now, calendar: calendar).count == 30)
    }

    private static func detail(todayCost: Double, monthCost: Double, highSessions: Int = 0) -> ProviderDetail {
        let tokens = TokenCount(inputTokens: 100, outputTokens: 10, cacheCreationTokens: 0, cacheReadTokens: 0)
        let effort = highSessions > 0
            ? [EffortPeriodSummary(
                period: .last30Days,
                levels: [EffortLevelCount(level: .high, sessionCount: highSessions)],
                classifiedSessionCount: highSessions,
                unclassifiedSessionCount: 0
            )]
            : []
        return ProviderDetail(
            today: TokenUsageSummary(tokens: tokens, costUSD: todayCost, period: .today),
            yesterday: TokenUsageSummary(tokens: .zero, costUSD: 0, period: .today),
            last30Days: TokenUsageSummary(tokens: tokens, costUSD: monthCost, period: .last30Days),
            byModel: ["claude-opus": tokens],
            dailyCosts: [todayCost],
            effortSummaries: effort
        )
    }

    private static func remoteLedger(
        deviceID: String,
        name: String,
        todayCost: Double,
        monthCost: Double,
        highSessions: Int = 0
    ) -> DeviceUsageLedger {
        DeviceUsageMerge.ledger(
            deviceID: deviceID,
            deviceName: name,
            details: [.claude: detail(todayCost: todayCost, monthCost: monthCost, highSessions: highSessions)]
        )
    }

    @Test @MainActor func macRevokeRemovesTheWholeContinuitySetup() async {
        let syncService = MockUsageSyncService()
        let viewModel = makeViewModel(syncService: syncService)

        await viewModel.revokeAppConnection()

        #expect(await syncService.didRevokeAll())
        #expect(await syncService.revokedDeviceValues().isEmpty)
    }

    @MainActor
    private func makeViewModel(syncService: MockUsageSyncService) -> UsageViewModel {
        UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            usageSyncService: syncService,
            defaults: TestUserDefaults().defaults
        )
    }

    private static func snapshot() -> UsageSnapshot {
        UsageSnapshot(
            session: UsageWindow(
                utilization: 20,
                resetsAt: Date().addingTimeInterval(3600),
                windowType: .session
            ),
            opus: UsageWindow(
                utilization: 30,
                resetsAt: Date().addingTimeInterval(7200),
                windowType: .opus
            ),
            sonnet: nil,
            fetchedAt: Date()
        )
    }
}
#endif

#if os(iOS)
@Suite("UsageViewModel mobile continuity acknowledgement")
struct UsageViewModelMobileContinuityTests {
    @Test @MainActor func refreshConsumesMacSnapshotWithoutProviderDependencies() async {
        let snapshot = Self.snapshot(
            session: 42,
            reset: Date().addingTimeInterval(3_600),
            fetchedAt: Date()
        )
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(SyncedUsageSnapshot(
            snapshot: snapshot,
            planType: "Max",
            providerSnapshots: [ClaudeAPIService.providerSnapshot(from: snapshot)],
            fetchedAt: snapshot.fetchedAt,
            syncGeneration: "cloudkit-only-refresh"
        ))
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            notificationService: MockNotificationService(),
            defaults: TestUserDefaults().defaults
        )

        await viewModel.refresh(force: true)

        #expect(viewModel.snapshot?.session?.utilization == 42)
        #expect(viewModel.snapshot?.fetchedAt == snapshot.fetchedAt)
        #expect(viewModel.providerUsage[.claude]?.windows.first?.utilization == 42)
    }

    /// A refresh the user asked for says why it brought nothing new, and says nothing when it did.
    @Test @MainActor func requestedRefreshSaysWhyNothingIsNew() async {
        let syncService = MockUsageSyncService()
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            notificationService: MockNotificationService(),
            defaults: TestUserDefaults().defaults
        )
        guard !viewModel.isOffline else { return }

        await viewModel.refreshOnRequest()
        #expect(viewModel.refreshNote == "No update from iCloud", "nothing could be read")

        let first = Self.snapshot(session: 20, reset: Date().addingTimeInterval(3_600), fetchedAt: Date())
        await syncService.configureFetchedSnapshot(Self.synced(first))
        await viewModel.refreshOnRequest()
        #expect(viewModel.refreshNote == nil, "newer usage arrived")

        await viewModel.refreshOnRequest()
        #expect(viewModel.refreshNote == "Nothing newer from your Mac")

        await syncService.configureLedgers([Self.monthLedger("mac", cost: 12)])
        await viewModel.refreshOnRequest()
        #expect(viewModel.refreshNote == nil, "only spend is newer")

        let codex = ProviderUsageSnapshot(
            provider: .codex,
            windows: [UsageWindow(utilization: 30, resetsAt: Date().addingTimeInterval(86_400), windowType: .codexWeekly)],
            fetchedAt: first.fetchedAt.addingTimeInterval(60)
        )
        await syncService.configureFetchedSnapshot(SyncedUsageSnapshot(
            snapshot: first,
            planType: "Pro",
            providerSnapshots: [ClaudeAPIService.providerSnapshot(from: first), codex],
            fetchedAt: first.fetchedAt
        ))
        await viewModel.refreshOnRequest()
        #expect(viewModel.refreshNote == nil, "only Codex is newer")

        viewModel.appConnectionRevoked = true
        await viewModel.refreshOnRequest()
        #expect(viewModel.refreshNote == "Resume sync in Settings")
    }

    /// A Mac shares a changed banked reset with its last fetch, so no other date moves.
    @Test @MainActor func requestedRefreshSaysNothingWhenOnlyBankedResetsAreNewer() async {
        let syncService = MockUsageSyncService()
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            notificationService: MockNotificationService(),
            defaults: TestUserDefaults().defaults
        )
        guard !viewModel.isOffline else { return }
        let now = Date()
        let snapshot = Self.snapshot(session: 20, reset: now.addingTimeInterval(3_600), fetchedAt: now)
        func refreshNote(sharing resets: RateLimitResetCredits?) async -> String? {
            var claude = ClaudeAPIService.providerSnapshot(from: snapshot)
            claude.rateLimitResetCredits = resets
            await syncService.configureFetchedSnapshot(SyncedUsageSnapshot(
                snapshot: snapshot, planType: "Pro", providerSnapshots: [claude], fetchedAt: snapshot.fetchedAt
            ))
            await viewModel.refreshOnRequest()
            return viewModel.refreshNote
        }
        let expiry = now.addingTimeInterval(86_400)
        let added = RateLimitResetCredits(availableCount: 1, expirations: [expiry], enteredAt: now.addingTimeInterval(-60))
        let removed = RateLimitResetCredits(availableCount: 0, enteredAt: now.addingTimeInterval(-30))
        let report = RateLimitResetCredits(availableCount: 1, expirations: [expiry], checkedAt: now.addingTimeInterval(-10))

        #expect(await refreshNote(sharing: nil) == nil, "the first usage")
        #expect(await refreshNote(sharing: added) == nil)
        #expect(await refreshNote(sharing: added) == "Nothing newer from your Mac")
        #expect(await refreshNote(sharing: removed) == nil)
        #expect(await refreshNote(sharing: report) == nil)
        #expect(await refreshNote(sharing: report) == "Nothing newer from your Mac")
    }

    /// Usage can be newer than what was on screen and still be old.
    @Test @MainActor func requestedRefreshSaysNothingWhenOldUsageIsNewer() async {
        let syncService = MockUsageSyncService()
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            notificationService: MockNotificationService(),
            defaults: TestUserDefaults().defaults
        )
        guard !viewModel.isOffline else { return }
        let reset = Date().addingTimeInterval(3_600)

        for hoursAgo in [10.0, 7.0] {
            let old = Self.snapshot(session: 20, reset: reset, fetchedAt: Date().addingTimeInterval(-hoursAgo * 3_600))
            await syncService.configureFetchedSnapshot(Self.synced(old))
            await viewModel.refreshOnRequest()
            #expect(viewModel.refreshNote == nil)
        }
        await viewModel.refreshOnRequest()
        #expect(viewModel.refreshNote == "Nothing newer from your Mac")
    }

    /// The sync bar is neutral while the Mac's usage is recent, and turns orange with time alone.
    @Test @MainActor func syncBarTurnsOrangeOnceTheMacsUsageIsOld() {
        let testDefaults = TestUserDefaults()
        let now = Date()
        let cached = Self.snapshot(session: 20, reset: now.addingTimeInterval(3_600), fetchedAt: now)
        UsageSnapshotStore(defaults: testDefaults.defaults).save(
            snapshot: cached,
            planType: "Pro",
            providerSnapshots: [ClaudeAPIService.providerSnapshot(from: cached)],
            fetchedAt: now
        )
        let viewModel = UsageViewModel(
            notificationService: MockNotificationService(),
            defaults: testDefaults.defaults
        )
        guard !viewModel.isOffline else { return } // Offline is always orange.

        #expect(!SyncAccessoryState(viewModel, now: now.addingTimeInterval(60)).needsAttention)
        #expect(SyncAccessoryState(viewModel, now: now.addingTimeInterval(7 * 3_600)).needsAttention)
        #expect(SyncAccessoryState(UsageViewModel(defaults: TestUserDefaults().defaults), now: now).needsAttention, "no Mac yet")
    }

    /// The Mac keeps sharing a failing provider's old limits beside current ones, and doesn't
    /// say that it is failing.
    @Test @MainActor func limitsAgeCoversTheOldestLimitsThatLookLive() {
        func age(claudeHoursAgo: Double) -> String? {
            let testDefaults = TestUserDefaults()
            let now = Date()
            let claude = Self.snapshot(
                session: 20, reset: now.addingTimeInterval(3_600), fetchedAt: now.addingTimeInterval(-claudeHoursAgo * 3_600)
            )
            let codex = ProviderUsageSnapshot(
                provider: .codex,
                windows: [UsageWindow(utilization: 30, resetsAt: now.addingTimeInterval(86_400), windowType: .codexWeekly)],
                fetchedAt: now
            )
            UsageSnapshotStore(defaults: testDefaults.defaults).save(
                snapshot: claude,
                planType: "Pro",
                providerSnapshots: [ClaudeAPIService.providerSnapshot(from: claude), codex],
                fetchedAt: claude.fetchedAt
            )
            let viewModel = UsageViewModel(notificationService: MockNotificationService(), defaults: testDefaults.defaults)
            #expect(viewModel.availableProviderSnapshots.count == 2)
            return viewModel.limitsAge(now: now)
        }
        // Offline, every provider says its own age.
        guard !UsageViewModel(defaults: TestUserDefaults().defaults).isOffline else { return }
        #expect(age(claudeHoursAgo: 5)?.contains("5") == true, "both look live: the older one")
        #expect(age(claudeHoursAgo: 7) == "just now", "Claude says its own age by now")
    }

    @Test @MainActor func cachedPreThresholdSnapshotAlertsAfterRelaunch() async {
        let reset = Date().addingTimeInterval(3_600)
        let cached = Self.snapshot(session: 20, reset: reset, fetchedAt: Date())
        let crossed = Self.snapshot(
            session: 30,
            reset: reset,
            fetchedAt: cached.fetchedAt.addingTimeInterval(60)
        )
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set(true, forKey: "notificationsEnabled")
        UsageSnapshotStore(defaults: testDefaults.defaults).save(
            snapshot: cached,
            planType: "Pro",
            fetchedAt: cached.fetchedAt
        )
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(Self.synced(crossed))
        let notifications = MockNotificationService()
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            notificationService: notifications,
            defaults: testDefaults.defaults
        )

        await viewModel.refreshContinuitySync()

        #expect(await notifications.thresholdCheckCount == 1)
        #expect(await notifications.lastOldSnapshot?.windows.first?.percentUsed == 20)
        #expect(await notifications.lastNewSnapshot?.windows.first?.percentUsed == 30)
    }

    @Test @MainActor func notificationsEvaluateOnlyNewFreshSyncedSnapshots() async {
        let reset = Date().addingTimeInterval(3_600)
        let initial = Self.snapshot(session: 20, reset: reset, fetchedAt: Date())
        let crossed = Self.snapshot(
            session: 30,
            reset: reset,
            fetchedAt: initial.fetchedAt.addingTimeInterval(60)
        )
        let syncService = MockUsageSyncService()
        let notifications = MockNotificationService()
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set(true, forKey: "notificationsEnabled")
        await syncService.configureFetchedSnapshot(Self.synced(initial))
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            notificationService: notifications,
            defaults: testDefaults.defaults
        )

        await viewModel.refreshContinuitySync()
        await syncService.configureFetchedSnapshot(Self.synced(crossed))
        await viewModel.refreshContinuitySync()
        await viewModel.refreshContinuitySync()
        await syncService.configureFetchedSnapshot(nil)
        await viewModel.refreshContinuitySync()
        let stale = Self.snapshot(
            session: 40,
            reset: reset,
            fetchedAt: Date().addingTimeInterval(-(Constants.syncFallbackThreshold + 60))
        )
        await syncService.configureFetchedSnapshot(Self.synced(stale))
        await viewModel.refreshContinuitySync()

        #expect(await notifications.thresholdCheckCount == 2)
        #expect(await notifications.lastOldSnapshot?.windows.first?.percentUsed == 20)
        #expect(await notifications.lastNewSnapshot?.windows.first?.percentUsed == 30)
    }

    @Test @MainActor func olderSyncedSnapshotFromAnotherMacDoesNotReplayAlerts() async {
        let reset = Date().addingTimeInterval(3_600)
        let fresh = Self.snapshot(session: 80, reset: reset, fetchedAt: Date())
        let older = Self.snapshot(
            session: 40,
            reset: reset,
            fetchedAt: fresh.fetchedAt.addingTimeInterval(-600)
        )
        let syncService = MockUsageSyncService()
        let notifications = MockNotificationService()
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set(true, forKey: "notificationsEnabled")
        await syncService.configureFetchedSnapshot(Self.synced(fresh))
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            notificationService: notifications,
            defaults: testDefaults.defaults
        )

        await viewModel.refreshContinuitySync()
        await syncService.configureFetchedSnapshot(Self.synced(older))
        await viewModel.refreshContinuitySync()
        await syncService.configureFetchedSnapshot(Self.synced(fresh))
        await viewModel.refreshContinuitySync()

        #expect(viewModel.snapshot?.session?.percentUsed == 80)
        #expect(await notifications.thresholdCheckCount == 1)
    }

    /// A Mac whose Codex login has lapsed keeps sharing its last reading beside current Claude limits.
    @Test @MainActor func olderCodexReadingFromAnotherMacIsNotShown() async {
        let now = Date()
        func record(minutesAgo: Double, codex: Double, codexHoursAgo: Double) -> SyncedUsageSnapshot {
            let claude = Self.snapshot(
                session: 20, reset: now.addingTimeInterval(3_600), fetchedAt: now.addingTimeInterval(-minutesAgo * 60)
            )
            let codexReadAt = now.addingTimeInterval(-codexHoursAgo * 3_600)
            return SyncedUsageSnapshot(
                snapshot: claude,
                planType: "Pro",
                providerSnapshots: [
                    ClaudeAPIService.providerSnapshot(from: claude),
                    ProviderUsageSnapshot(
                        provider: .codex,
                        windows: [UsageWindow(
                            utilization: codex, resetsAt: codexReadAt.addingTimeInterval(7_200), windowType: .codexWeekly
                        )],
                        fetchedAt: codexReadAt
                    ),
                ],
                fetchedAt: claude.fetchedAt
            )
        }
        let syncService = MockUsageSyncService()
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            notificationService: MockNotificationService(),
            defaults: TestUserDefaults().defaults
        )

        await syncService.configureFetchedSnapshot(record(minutesAgo: 3, codex: 60, codexHoursAgo: 0))
        await viewModel.refreshContinuitySync()
        await syncService.configureFetchedSnapshot(record(minutesAgo: 1, codex: 80, codexHoursAgo: 72))
        await viewModel.refreshContinuitySync()

        #expect(viewModel.usageSnapshot(for: .claude)?.fetchedAt == now.addingTimeInterval(-60), "the record was used")
        #expect(viewModel.usageSnapshot(for: .codex)?.windows.first?.percentUsed == 60)
    }

    @Test @MainActor func disabledUsageAlertsSkipSyncedSnapshotEvaluation() async {
        let syncService = MockUsageSyncService()
        let notifications = MockNotificationService()
        let snapshot = Self.snapshot(
            session: 30,
            reset: Date().addingTimeInterval(3_600),
            fetchedAt: Date()
        )
        await syncService.configureFetchedSnapshot(Self.synced(snapshot))
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            notificationService: notifications,
            defaults: TestUserDefaults().defaults
        )

        await viewModel.refreshContinuitySync()

        #expect(!viewModel.notificationsEnabled)
        #expect(await notifications.thresholdCheckCount == 0)
    }

    @Test @MainActor func syncedProviderSnapshotsAreAvailableOnMobile() async {
        let snapshot = Self.snapshot()
        let effortSummary = EffortPeriodSummary(
            period: .last30Days,
            levels: [EffortLevelCount(level: .xhigh, sessionCount: 12)],
            classifiedSessionCount: 12,
            unclassifiedSessionCount: 2
        )
        let codexWindow = UsageWindow(
            utilization: 54,
            resetsAt: Date().addingTimeInterval(3_600),
            windowType: .codexFiveHour
        )
        let codexSnapshot = ProviderUsageSnapshot(
            provider: .codex,
            windows: [codexWindow],
            planName: "Plus",
            effortSummaries: [effortSummary],
            fetchedAt: snapshot.fetchedAt
        )
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(
            SyncedUsageSnapshot(
                snapshot: snapshot,
                planType: "Pro",
                providerSnapshots: [codexSnapshot],
                fetchedAt: snapshot.fetchedAt,
                syncGeneration: "mobile-generation"
            )
        )
        let testDefaults = TestUserDefaults()
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            defaults: testDefaults.defaults
        )

        await viewModel.refreshContinuitySync()

        #expect(viewModel.usageSnapshot(for: .codex)?.planName == "Plus")
        #expect(viewModel.usageSnapshot(for: .codex)?.windows.map(\.windowType) == [.codexFiveHour])
        #expect(viewModel.effortSummary(for: .codex, period: .last30Days) == effortSummary)
        #expect(viewModel.hasProviderData(.codex))

        let relaunchedViewModel = UsageViewModel(
            usageSyncService: MockUsageSyncService(),
            defaults: testDefaults.defaults
        )

        #expect(relaunchedViewModel.effortSummary(for: .codex, period: .last30Days) == effortSummary)
    }

    /// The Mac may be off, so nothing newer arrives to say that one was used.
    @Test(arguments: [(hoursAgo: 1.0, isListed: true), (hoursAgo: 25.0, isListed: false)])
    @MainActor func claudePageDropsAReportOlderThanADay(hoursAgo: Double, isListed: Bool) {
        let now = Date()
        let resets = RateLimitResetCredits(
            availableCount: 1,
            expirations: [now.addingTimeInterval(7 * 86_400)],
            checkedAt: now.addingTimeInterval(-hoursAgo * 3_600)
        )
        let claude = ProviderUsageSnapshot(provider: .claude, windows: [], rateLimitResetCredits: resets, fetchedAt: now)
        #expect(ProviderDetailView.resetCredits(in: claude, now: now) == (isListed ? resets : nil))
    }

    @Test @MainActor func claudePageListsResetsAddedByHandUntilTheyExpire() {
        let now = Date()
        let expiry = now.addingTimeInterval(7 * 86_400)
        func listed(count: Int, _ expirations: [Date], at date: Date) -> [Date]? {
            let resets = RateLimitResetCredits(
                availableCount: count, expirations: expirations, enteredAt: now.addingTimeInterval(-30 * 86_400)
            )
            let claude = ProviderUsageSnapshot(provider: .claude, windows: [], rateLimitResetCredits: resets, fetchedAt: now)
            return ProviderDetailView.resetCredits(in: claude, now: date)?.expirations
        }
        #expect(listed(count: 1, [expiry], at: now) == [expiry], "however long ago it was added")
        #expect(listed(count: 1, [expiry], at: expiry) == nil)
        #expect(listed(count: 0, [], at: now) == nil, "removed on the Mac")
    }

    /// Version 1.0.0 shares level 1, without banked resets.
    @Test @MainActor func claudePageAsksForANewerMacUntilOneSharesBankedResets() async {
        func note(levels: [Int]) async -> String? {
            let syncService = MockUsageSyncService()
            await syncService.configureLedgers(levels.map { level in
                DeviceUsageLedger(
                    deviceID: "mac-\(level)", deviceName: "Mac", anchorDay: DeviceUsageLedger.dayKey(for: Date()),
                    publishedAt: Date(), providers: [], featureLevel: level
                )
            })
            let viewModel = UsageViewModel(usageSyncService: syncService, defaults: TestUserDefaults().defaults)
            await syncService.configureFetchedSnapshot(Self.synced(Self.snapshot()))
            await viewModel.refreshContinuitySync()
            #expect(viewModel.deviceLedgers.count == levels.count)
            return ProviderDetailView.bankedResetsUpdateNote(in: viewModel)
        }
        #expect(await note(levels: [1])?.contains("on your Mac") == true)
        #expect(await note(levels: [1, ContinuityFeature.currentLevel]) == nil, "one Mac is enough")
        #expect(await note(levels: []) == nil)
    }

    /// The sentence has to survive the trip from the Mac, and be about the expiry shown above it.
    @Test @MainActor func claudePageSaysHowMuchWillBeUsedWhenAResetExpires() async throws {
        let now = Date()
        func days(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
        // Four of seven days in.
        let weekly = UsageWindow(utilization: 40, resetsAt: days(3), windowType: .opus)
        func note(expirations: [Date], weekly weeklyExpirations: [Date], fetchedAt: Date = now) async throws -> String? {
            let snapshot = UsageSnapshot(session: nil, opus: weekly, sonnet: nil, fetchedAt: fetchedAt)
            var claude = ClaudeAPIService.providerSnapshot(from: snapshot)
            claude.rateLimitResetCredits = RateLimitResetCredits(
                availableCount: expirations.count, expirations: expirations, weeklyExpirations: weeklyExpirations, checkedAt: now
            )
            let sent = try JSONDecoder().decode(ProviderUsageSnapshot.self, from: JSONEncoder().encode(claude))
            let syncService = MockUsageSyncService()
            await syncService.configureFetchedSnapshot(SyncedUsageSnapshot(
                snapshot: snapshot, planType: "Max", providerSnapshots: [sent], fetchedAt: fetchedAt, syncGeneration: "generation"
            ))
            let viewModel = UsageViewModel(usageSyncService: syncService, defaults: TestUserDefaults().defaults)
            await viewModel.refreshContinuitySync()
            let usage = try #require(viewModel.usageSnapshot(for: .claude))
            let credits = try #require(ProviderDetailView.resetCredits(in: usage, now: now))
            return ProviderDetailView.resetPaceNote(credits, for: .claude, in: viewModel, now: now)
        }
        #expect(try await note(expirations: [days(1), days(2)], weekly: [days(1), days(2)])
            == "At this pace, you’ll have used about 50% when this expires.")
        #expect(try await note(expirations: [days(1), days(2)], weekly: [days(2)]) == nil, "another reset expires first")
        #expect(try await note(expirations: [days(1)], weekly: [days(1)], fetchedAt: days(-0.5)) == nil, "the limits are out of date")
    }

    /// Every Mac writes the same record, but only one that may ask Claude Code knows the resets.
    @Test(arguments: [(hoursAgo: 1.0, isKept: true), (hoursAgo: 25.0, isKept: false)])
    @MainActor func anotherMacDoesNotHideBankedResets(hoursAgo: Double, isKept: Bool) async {
        let expiry = Date().addingTimeInterval(3 * 86_400)
        let syncService = MockUsageSyncService()
        let testDefaults = TestUserDefaults()
        var fetchedAt = Date().addingTimeInterval(-60)
        func share(_ resets: RateLimitResetCredits?) async {
            fetchedAt.addTimeInterval(1)
            let snapshot = Self.snapshot(session: 40, reset: Date().addingTimeInterval(3_600), fetchedAt: fetchedAt)
            var claude = ClaudeAPIService.providerSnapshot(from: snapshot)
            claude.rateLimitResetCredits = resets
            await syncService.configureFetchedSnapshot(SyncedUsageSnapshot(
                snapshot: snapshot, planType: "Max", providerSnapshots: [claude], fetchedAt: fetchedAt, syncGeneration: UUID().uuidString
            ))
            // A new model each time, as after a relaunch.
            await UsageViewModel(usageSyncService: syncService, defaults: testDefaults.defaults).refreshContinuitySync()
        }
        func shown() -> RateLimitResetCredits? {
            UsageViewModel(usageSyncService: syncService, defaults: testDefaults.defaults)
                .usageSnapshot(for: .claude)?.rateLimitResetCredits
        }

        let checkedAt = Date().addingTimeInterval(-hoursAgo * 3_600)
        await share(RateLimitResetCredits(availableCount: 1, expirations: [expiry], checkedAt: checkedAt))
        #expect(shown()?.expirations == [expiry])
        await share(nil)
        #expect(shown()?.expirations == (isKept ? [expiry] : nil))

        // The Mac that knows says the reset was used.
        await share(RateLimitResetCredits(availableCount: 0, checkedAt: Date()))
        #expect(shown()?.availableCount == 0)
    }

    /// Resets added by hand on one Mac outlast what other Macs share, but not a recent report.
    @Test @MainActor func resetsAddedByHandStayUntilSomethingBetterIsShared() async {
        let syncService = MockUsageSyncService()
        let testDefaults = TestUserDefaults()
        var fetchedAt = Date().addingTimeInterval(-60)
        func received(_ resets: RateLimitResetCredits?, secondsAfterLast: Double = 1) async -> RateLimitResetCredits? {
            fetchedAt.addTimeInterval(secondsAfterLast)
            let snapshot = Self.snapshot(session: 40, reset: Date().addingTimeInterval(3_600), fetchedAt: fetchedAt)
            var claude = ClaudeAPIService.providerSnapshot(from: snapshot)
            claude.rateLimitResetCredits = resets
            await syncService.configureFetchedSnapshot(SyncedUsageSnapshot(
                snapshot: snapshot, planType: "Max", providerSnapshots: [claude], fetchedAt: fetchedAt, syncGeneration: UUID().uuidString
            ))
            // A new model each time, as after a relaunch.
            await UsageViewModel(usageSyncService: syncService, defaults: testDefaults.defaults).refreshContinuitySync()
            return UsageViewModel(usageSyncService: syncService, defaults: testDefaults.defaults)
                .usageSnapshot(for: .claude)?.rateLimitResetCredits
        }
        // Whole seconds, so that a date read back from the cache is equal.
        func daysFromNow(_ days: Double) -> Date {
            Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + days * 86_400).rounded())
        }
        let older = RateLimitResetCredits(availableCount: 1, expirations: [daysFromNow(3)], enteredAt: daysFromNow(-5))
        let newer = RateLimitResetCredits(availableCount: 1, expirations: [daysFromNow(4)], enteredAt: daysFromNow(-4))
        let removed = RateLimitResetCredits(availableCount: 0, enteredAt: daysFromNow(-3))
        let newest = RateLimitResetCredits(availableCount: 1, expirations: [daysFromNow(2)], enteredAt: daysFromNow(-1))
        let staleReport = RateLimitResetCredits(availableCount: 1, expirations: [daysFromNow(5)], checkedAt: daysFromNow(-2))
        let report = RateLimitResetCredits(availableCount: 1, expirations: [daysFromNow(6)], checkedAt: daysFromNow(-0.1))

        #expect(await received(staleReport) == staleReport)
        #expect(await received(older) == older, "instead of a report over a day old")
        #expect(await received(nil) == older, "another Mac does not know")
        #expect(await received(newer) == newer)
        #expect(await received(older) == newer, "another Mac's older ones")
        #expect(await received(removed) == removed)
        #expect(await received(older) == removed)

        // A Mac whose limits are paused shares its last fetch, older than the one shown here.
        #expect(await received(newest, secondsAfterLast: -30) == newest)
        #expect(await received(nil, secondsAfterLast: -1) == newest)

        #expect(await received(report, secondsAfterLast: 60) == report)
        #expect(await received(newest) == report, "a recent report comes first")
    }

    @Test @MainActor func newerEffortOnlySyncClearsStaleClaudeQuota() async {
        let testDefaults = TestUserDefaults()
        let syncService = MockUsageSyncService()
        let oldQuota = Self.snapshot(
            session: 72,
            reset: Date().addingTimeInterval(3_600),
            fetchedAt: Date().addingTimeInterval(-60)
        )
        await syncService.configureFetchedSnapshot(
            SyncedUsageSnapshot(
                snapshot: oldQuota,
                planType: "Pro",
                fetchedAt: oldQuota.fetchedAt,
                syncGeneration: "quota-generation"
            )
        )
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            defaults: testDefaults.defaults
        )
        await viewModel.refreshContinuitySync()
        #expect(viewModel.snapshot?.session?.percentUsed == 72)

        let effortSummary = EffortPeriodSummary(
            period: .last30Days,
            levels: [EffortLevelCount(level: .high, sessionCount: 4)],
            classifiedSessionCount: 4,
            unclassifiedSessionCount: 1
        )
        let effortFetchedAt = Date()
        let effortOnlyClaude = ProviderUsageSnapshot(
            provider: .claude,
            windows: [],
            planName: "Pro",
            effortSummaries: [effortSummary],
            fetchedAt: effortFetchedAt
        )
        await syncService.configureFetchedSnapshot(
            SyncedUsageSnapshot(
                planType: "Pro",
                providerSnapshots: [effortOnlyClaude],
                fetchedAt: effortFetchedAt,
                syncGeneration: "effort-generation"
            )
        )

        await viewModel.refreshContinuitySync()

        #expect(viewModel.snapshot == nil)
        #expect(viewModel.usageSnapshot(for: .claude)?.windows.isEmpty == true)
        #expect(viewModel.effortSummary(for: .claude, period: .last30Days) == effortSummary)
        #expect(viewModel.hasProviderData(.claude))
        #expect(viewModel.availableProviderSnapshots.map(\.provider) == [.claude])

        let relaunchedViewModel = UsageViewModel(
            usageSyncService: MockUsageSyncService(),
            defaults: testDefaults.defaults
        )
        #expect(relaunchedViewModel.snapshot == nil)
        #expect(relaunchedViewModel.effortSummary(for: .claude, period: .last30Days) == effortSummary)
        #expect(relaunchedViewModel.availableProviderSnapshots.map(\.provider) == [.claude])
    }

    @Test @MainActor func disabledSyncedProviderSnapshotsStayHiddenOnMobileWithoutClaudeSnapshot() async {
        let fetchedAt = Date()
        let codexWindow = UsageWindow(
            utilization: 54,
            resetsAt: Date().addingTimeInterval(3_600),
            windowType: .codexFiveHour
        )
        let openCodeGoWindow = UsageWindow(
            utilization: 28,
            resetsAt: Date().addingTimeInterval(7_200),
            windowType: .openCodeGoFiveHour
        )
        let codexSnapshot = ProviderUsageSnapshot(
            provider: .codex,
            windows: [codexWindow],
            planName: "Plus",
            fetchedAt: fetchedAt
        )
        let openCodeGoSnapshot = ProviderUsageSnapshot(
            provider: .openCodeGo,
            windows: [openCodeGoWindow],
            planName: "Go",
            fetchedAt: fetchedAt
        )
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(
            SyncedUsageSnapshot(
                planType: "Free",
                providerSnapshots: [codexSnapshot, openCodeGoSnapshot],
                fetchedAt: fetchedAt,
                syncGeneration: "provider-only-generation"
            )
        )
        let viewModel = Self.makeViewModel(syncService: syncService)

        await viewModel.refreshContinuitySync()

        #expect(viewModel.snapshot == nil)
        #expect(viewModel.usageSnapshot(for: .codex)?.planName == "Plus")
        #expect(viewModel.usageSnapshot(for: .codex)?.windows.map(\.windowType) == [.codexFiveHour])
        #expect(viewModel.usageSnapshot(for: .openCodeGo) == nil)
        #expect(viewModel.hasProviderData(.codex))
        #expect(!viewModel.hasProviderData(.openCodeGo))
        #expect(!viewModel.hasProviderData(.claude))
        #expect(viewModel.availableProviderSnapshots.map(\.provider) == [.codex])
        guard case .syncedFromMac = viewModel.appConnectionStatus else {
            Issue.record("Expected provider-only sync to be a connected mobile state")
            return
        }
    }

    @Test @MainActor func staleProviderOnlySyncReplacesCachedClaudeDataOnMobile() async {
        let cachedClaude = Self.snapshot(
            session: 15,
            reset: Date().addingTimeInterval(3_600),
            fetchedAt: Date().addingTimeInterval(-22 * 3_600)
        )
        let fetchedAt = Date().addingTimeInterval(-(Constants.syncFallbackThreshold + 60))
        let codexSnapshot = ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                UsageWindow(
                    utilization: 54,
                    resetsAt: Date().addingTimeInterval(3_600),
                    windowType: .codexFiveHour
                ),
            ],
            planName: "Plus",
            fetchedAt: fetchedAt
        )
        let testDefaults = TestUserDefaults()
        UsageSnapshotStore(defaults: testDefaults.defaults).save(
            snapshot: cachedClaude,
            planType: "Max",
            fetchedAt: cachedClaude.fetchedAt
        )
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(
            SyncedUsageSnapshot(
                planType: "Free",
                providerSnapshots: [codexSnapshot],
                fetchedAt: fetchedAt,
                syncGeneration: "stale-provider-generation"
            )
        )
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            defaults: testDefaults.defaults
        )

        await viewModel.refreshContinuitySync()

        #expect(viewModel.snapshot == nil)
        #expect(viewModel.planType == "Free")
        #expect(viewModel.usageSnapshot(for: .codex)?.planName == "Plus")
        #expect(viewModel.hasProviderData(.codex))
        #expect(!viewModel.hasProviderData(.claude))
        #expect(viewModel.availableProviderSnapshots.map(\.provider) == [.codex])
        #expect(viewModel.isUsingCachedData)
        #expect(await syncService.acknowledgementCount() == 0)
    }

    @Test @MainActor func receiptFailureDoesNotDiscardFetchedSnapshot() async {
        let snapshot = UsageSnapshot(
            session: UsageWindow(
                utilization: 20,
                resetsAt: Date().addingTimeInterval(3600),
                windowType: .session
            ),
            opus: UsageWindow(
                utilization: 30,
                resetsAt: Date().addingTimeInterval(7200),
                windowType: .opus
            ),
            sonnet: nil,
            fetchedAt: Date()
        )
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(
            SyncedUsageSnapshot(
                snapshot: snapshot,
                planType: "Pro",
                fetchedAt: snapshot.fetchedAt,
                syncGeneration: "mobile-generation"
            )
        )
        await syncService.configureAcknowledgementError(
            .recordOperationFailed(recordName: "continuity-iphone", message: "offline")
        )
        let viewModel = UsageViewModel(
            usageSyncService: syncService,
            defaults: TestUserDefaults().defaults
        )

        await viewModel.refreshContinuitySync()

        #expect(viewModel.snapshot?.fetchedAt == snapshot.fetchedAt)
        guard case .syncedFromMac = viewModel.appConnectionStatus else {
            Issue.record("Expected the fetched snapshot to remain applied")
            return
        }
        #expect(await syncService.acknowledgementCount() == 1)
        #expect(await syncService.ensureSnapshotSubscriptionCount() == 0)
    }

    @Test @MainActor func receiptWriteRecoversOnTheNextRefresh() async {
        let snapshot = Self.snapshot()
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(
            SyncedUsageSnapshot(
                snapshot: snapshot,
                planType: "Pro",
                fetchedAt: snapshot.fetchedAt,
                syncGeneration: "mobile-generation"
            )
        )
        await syncService.configureAcknowledgementError(
            .recordOperationFailed(recordName: "continuity-mobile", message: "offline")
        )
        let viewModel = Self.makeViewModel(syncService: syncService)

        await viewModel.refreshContinuitySync()
        #expect(await syncService.successfullyAcknowledgedDevices().isEmpty)

        await syncService.configureAcknowledgementError(nil)
        await viewModel.refreshContinuitySync()

        #expect(await syncService.successfullyAcknowledgedDevices().count == 1)
        #expect(viewModel.snapshot?.fetchedAt == snapshot.fetchedAt)
        #expect(await syncService.ensureSnapshotSubscriptionCount() == 1)
    }

    @Test @MainActor func successfulAckRegistersSilentPushSubscription() async {
        let snapshot = Self.snapshot()
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(
            SyncedUsageSnapshot(
                snapshot: snapshot,
                planType: "Pro",
                fetchedAt: snapshot.fetchedAt,
                syncGeneration: "mobile-generation"
            )
        )
        let viewModel = Self.makeViewModel(syncService: syncService)

        await viewModel.refreshContinuitySync()

        #expect(await syncService.successfullyAcknowledgedDevices().count == 1)
        #expect(await syncService.ensureSnapshotSubscriptionCount() == 1)
    }

    @Test @MainActor func missingMacSnapshotDoesNotRegisterSilentPushSubscription() async {
        let syncService = MockUsageSyncService()
        let viewModel = Self.makeViewModel(syncService: syncService)

        await viewModel.refreshContinuitySync()

        #expect(await syncService.acknowledgementCount() == 0)
        #expect(await syncService.ensureSnapshotSubscriptionCount() == 0)
    }

    @Test @MainActor func mobileRevokeRemovesOnlyTheCurrentPlatformReceipt() async {
        let syncService = MockUsageSyncService()
        let viewModel = Self.makeViewModel(syncService: syncService)
        let expectedDevice: UsageSyncDevice = UIDevice.current.userInterfaceIdiom == .pad
            ? .iPad
            : .iPhone

        await viewModel.revokeAppConnection()

        #expect(await syncService.didRevokeAll() == false)
        #expect(await syncService.revokedDeviceValues() == [expectedDevice])
    }

    @Test @MainActor func sameGenerationIsAcknowledgedOnlyOnce() async {
        let snapshot = Self.snapshot()
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(Self.synced(snapshot, generation: "generation-1"))
        let viewModel = Self.makeViewModel(syncService: syncService)

        await viewModel.refreshContinuitySync()
        await viewModel.refreshContinuitySync()

        #expect(await syncService.acknowledgementCount() == 1)

        let newer = Self.snapshot(
            session: 25,
            reset: Date().addingTimeInterval(3_600),
            fetchedAt: snapshot.fetchedAt.addingTimeInterval(60)
        )
        await syncService.configureFetchedSnapshot(Self.synced(newer, generation: "generation-2"))
        await viewModel.refreshContinuitySync()

        #expect(await syncService.acknowledgementCount() == 2)
    }

    @Test @MainActor func reconnectAcknowledgesTheSameGenerationAgain() async {
        let snapshot = Self.snapshot()
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(Self.synced(snapshot, generation: "generation-1"))
        let viewModel = Self.makeViewModel(syncService: syncService)

        await viewModel.refreshContinuitySync()
        await viewModel.revokeAppConnection()
        await viewModel.resumeAppConnection()

        #expect(await syncService.successfullyAcknowledgedDevices().count == 2)
    }

    @Test @MainActor func disconnectMirrorsRevokedFlagIntoWidgetStorage() async {
        let suiteName = "AgentUsageTests.widget.\(#function)"
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        let widgetStorage = WidgetDataStorage(suiteName: suiteName)
        let viewModel = Self.makeViewModel(
            syncService: MockUsageSyncService(),
            widgetStorage: widgetStorage
        )
        #expect(!widgetStorage.isConnectionRevoked)

        await viewModel.revokeAppConnection()
        #expect(widgetStorage.isConnectionRevoked)

        await viewModel.resumeAppConnection()
        #expect(!widgetStorage.isConnectionRevoked)
    }

    @Test @MainActor func launchMirrorsStoredRevokedFlagIntoWidgetStorage() {
        let suiteName = "AgentUsageTests.widget.\(#function)"
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        let widgetStorage = WidgetDataStorage(suiteName: suiteName)
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set(true, forKey: Constants.continuitySyncRevokedKey)

        _ = UsageViewModel(
            usageSyncService: MockUsageSyncService(),
            widgetStorage: widgetStorage,
            defaults: testDefaults.defaults
        )

        #expect(widgetStorage.isConnectionRevoked)
    }

    @Test @MainActor func withoutProOnlyTheMainMacIsShown() async {
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(Self.synced(Self.snapshot()))
        await syncService.configureLedgers([
            Self.monthLedger("laptop", name: "Laptop", cost: 4),
            Self.monthLedger("work", name: "Work", cost: 20),
        ])
        let viewModel = Self.makeViewModel(syncService: syncService)
        await viewModel.refresh(force: true)

        // All Macs is the stored default, but without Pro only the main Mac shows.
        #expect(viewModel.showsUsageSourcePicker)
        #expect(viewModel.effectiveUsageSource == .mac(id: "work"))
        #expect(viewModel.providerDetail(for: .claude)?.last30Days.costUSD == 20)
        let locked = viewModel.usageSourceOptions.filter(\.isLocked).map(\.title)
        #expect(locked == ["All Macs", "Laptop"])
        #expect(viewModel.isUsageSourceLocked(.mac(id: "laptop")))
        #expect(!viewModel.isUsageSourceLocked(.mac(id: "work")))

        // A stored choice of another Mac does not get past the limit.
        viewModel.usageSource = .mac(id: "laptop")
        #expect(viewModel.effectiveUsageSource == .mac(id: "work"))
    }

    @Test @MainActor func proShowsEveryMacAndAllMacs() async {
        let syncService = MockUsageSyncService()
        await syncService.configureFetchedSnapshot(Self.synced(Self.snapshot()))
        await syncService.configureLedgers([
            Self.monthLedger("laptop", name: "Laptop", cost: 4),
            Self.monthLedger("work", name: "Work", cost: 20),
        ])
        let viewModel = Self.makeViewModel(syncService: syncService)
        await viewModel.refresh(force: true)

        await viewModel.setProUnlocked(true)

        #expect(viewModel.usageSourceOptions.allSatisfy { !$0.isLocked })
        #expect(viewModel.effectiveUsageSource == .allMacs)
        #expect(viewModel.providerDetail(for: .claude)?.last30Days.costUSD == 24)
        viewModel.usageSource = .mac(id: "laptop")
        #expect(viewModel.effectiveUsageSource == .mac(id: "laptop"))

        // A refund brings the limit back without losing the stored choice.
        await viewModel.setProUnlocked(false)
        #expect(viewModel.effectiveUsageSource == .mac(id: "work"))
        #expect(viewModel.usageSource == .mac(id: "laptop"))
    }

    @MainActor
    private static func makeViewModel(
        syncService: MockUsageSyncService,
        widgetStorage: WidgetDataStorage? = nil,
        test: String = #function
    ) -> UsageViewModel {
        let suiteName = "AgentUsageTests.widget.\(test)"
        if widgetStorage == nil {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }
        return UsageViewModel(
            usageSyncService: syncService,
            widgetStorage: widgetStorage ?? WidgetDataStorage(suiteName: suiteName),
            defaults: TestUserDefaults().defaults
        )
    }

    private static func snapshot() -> UsageSnapshot {
        snapshot(
            session: 20,
            reset: Date().addingTimeInterval(3_600),
            fetchedAt: Date()
        )
    }

    private static func snapshot(
        session: Double,
        reset: Date,
        fetchedAt: Date
    ) -> UsageSnapshot {
        UsageSnapshot(
            session: UsageWindow(
                utilization: session,
                resetsAt: reset,
                windowType: .session
            ),
            opus: UsageWindow(
                utilization: 30,
                resetsAt: Date().addingTimeInterval(7200),
                windowType: .opus
            ),
            sonnet: nil,
            fetchedAt: fetchedAt
        )
    }

    private static func synced(_ snapshot: UsageSnapshot) -> SyncedUsageSnapshot {
        SyncedUsageSnapshot(
            snapshot: snapshot,
            planType: "Pro",
            fetchedAt: snapshot.fetchedAt
        )
    }

    /// A ledger with only Claude's 30-day cost and input tokens set.
    private static func monthLedger(_ id: String, name: String = "Mac", cost: Double, inputTokens: Int = 0) -> DeviceUsageLedger {
        DeviceUsageLedger(
            deviceID: id,
            deviceName: name,
            anchorDay: DeviceUsageLedger.dayKey(for: Date(), calendar: .current),
            publishedAt: Date(),
            providers: [ProviderLedger(
                provider: .claude,
                today: .zero,
                yesterday: .zero,
                last30Days: LedgerTotals(tokens: LedgerTokens(input: inputTokens), costUSD: cost),
                byModel: [:],
                dailyCosts: [],
                lastUsedAt: nil
            )]
        )
    }

    private static func synced(_ snapshot: UsageSnapshot, generation: String) -> SyncedUsageSnapshot {
        SyncedUsageSnapshot(
            snapshot: snapshot,
            planType: "Pro",
            fetchedAt: snapshot.fetchedAt,
            syncGeneration: generation
        )
    }
}
#endif

#if os(macOS)
// MARK: - Claude Banked Resets

/// Resets added by hand. `ClaudeLoginRenewalTests` covers the ones Claude Code reports.
@Suite("Claude resets added by hand")
@MainActor
struct CustomClaudeResetTests {
    private let testDefaults = TestUserDefaults()

    private func makeViewModel() -> UsageViewModel {
        UsageViewModel(
            credentialProvider: MockCredentialProvider(),
            apiService: MockAPIService(),
            defaults: testDefaults.defaults
        )
    }

    @Test func addedResetsAreKeptAndCanBeRemoved() {
        let first = Date().addingTimeInterval(86_400)
        let second = Date().addingTimeInterval(2 * 86_400)
        let viewModel = makeViewModel()
        viewModel.addCustomClaudeReset(expiringAt: second)
        viewModel.addCustomClaudeReset(expiringAt: first)

        let relaunched = makeViewModel()
        #expect(relaunched.claudeBankedResets()?.expirations == [first, second], "soonest first")
        #expect(relaunched.claudeBankedResets()?.weeklyExpirations == [], "which limit they refill is not known")
        relaunched.removeCustomClaudeReset(expiringAt: first)
        #expect(relaunched.claudeBankedResets()?.expirations == [second])
    }

    @Test func expiredResetsDropOff() {
        let now = Date()
        let soon = now.addingTimeInterval(60)
        let later = now.addingTimeInterval(86_400)
        let viewModel = makeViewModel()
        viewModel.addCustomClaudeReset(expiringAt: later)
        viewModel.addCustomClaudeReset(expiringAt: soon)
        viewModel.addCustomClaudeReset(expiringAt: now.addingTimeInterval(-60))

        #expect(viewModel.customClaudeResets == [soon, later], "never one already past")
        #expect(viewModel.claudeBankedResets(now: soon)?.expirations == [later])
        #expect(viewModel.claudeBankedResets(now: later) == nil)
    }

    @Test func changesAreSharedRightAway() async {
        let expiry = Date().addingTimeInterval(86_400)
        let credentials = MockCredentialProvider()
        await credentials.configure(credentials: MockCredentialProvider.validCredentials())
        let syncService = MockUsageSyncService()
        let api = MockAPIService()
        await api.setMockSnapshot(UsageSnapshot(
            session: UsageWindow(utilization: 40, resetsAt: Date().addingTimeInterval(3_600), windowType: .session),
            opus: UsageWindow(utilization: 20, resetsAt: Date().addingTimeInterval(86_400), windowType: .opus),
            sonnet: nil,
            fetchedAt: Date()
        ))
        func makeViewModel() -> UsageViewModel {
            UsageViewModel(
                credentialProvider: credentials, apiService: api, usageSyncService: syncService, defaults: testDefaults.defaults
            )
        }
        func shared() async -> RateLimitResetCredits? {
            await syncService.lastPublishedProviderSnapshots()?.first { $0.provider == .claude }?.rateLimitResetCredits
        }
        func waitUntilShared(_ expirations: [Date]) async {
            for _ in 0..<500 where await shared()?.expirations != expirations {
                try? await Task.sleep(for: .milliseconds(10))
            }
        }

        let viewModel = makeViewModel()
        await viewModel.refresh(force: true)
        await viewModel.refreshContinuitySync()
        #expect(await syncService.lastPublishedProviderSnapshots()?.contains { $0.provider == .claude } == true)
        #expect(await shared() == nil, "nothing was ever added here, so this Mac does not know")

        viewModel.addCustomClaudeReset(expiringAt: expiry)
        await waitUntilShared([expiry])
        let added = await shared()
        #expect(added?.expirations == [expiry])
        #expect(added?.enteredAt != nil)
        #expect(added?.weeklyExpirations == [])

        let relaunched = makeViewModel()
        await relaunched.refresh(force: true)
        await relaunched.refreshContinuitySync()
        #expect(await shared() == added, "opening the app again is not a change")

        relaunched.removeCustomClaudeReset(expiringAt: expiry)
        await waitUntilShared([])
        let removed = await shared()
        #expect(removed?.availableCount == 0, "tells iPhone and iPad that it was removed")
        #expect((removed?.enteredAt ?? .distantPast) > (added?.enteredAt ?? .distantFuture))

        // Changed again while the change before it is still being shared.
        await syncService.holdNextPublish()
        relaunched.addCustomClaudeReset(expiringAt: expiry)
        for _ in 0..<500 where await !syncService.isHoldingPublish { try? await Task.sleep(for: .milliseconds(10)) }
        let publishes = await syncService.publishCount
        relaunched.removeCustomClaudeReset(expiringAt: expiry)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(await syncService.publishCount == publishes, "waits, or the older list could be the one that is kept")
        await syncService.releasePublish()
        for _ in 0..<500 where await syncService.publishCount == publishes { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(await shared()?.expirations == [])
    }
}
#endif

actor MockUsageSyncService: UsageSyncServicing {
    private var publication = PublishedUsageSnapshot(
        syncGeneration: "generation",
        fetchedAt: Date()
    )
    private var publishError: UsageSyncError?
    private var fetchedSnapshot: SyncedUsageSnapshot?
    private var acknowledgementError: UsageSyncError?
    private var receiptValues: [UsageSyncDevice: ContinuityReceipt] = [:]
    private var receiptError: UsageSyncError?
    private var acknowledgementCalls = 0
    private var acknowledgedDevices: [UsageSyncDevice] = []
    private var revokedDevices: [UsageSyncDevice] = []
    private var revokedAll = false
    private var publishedProviderSnapshots: [ProviderUsageSnapshot]?
    private var ensureSnapshotSubscriptionCalls = 0
    private var ledgersByDevice: [String: DeviceUsageLedger] = [:]
    private var publishedLedgerValues: [DeviceUsageLedger] = []

    func configureLedgers(_ ledgers: [DeviceUsageLedger]) {
        for ledger in ledgers {
            ledgersByDevice[ledger.deviceID] = ledger
        }
    }

    func publishedLedgers() -> [DeviceUsageLedger] {
        publishedLedgerValues
    }

    private var ledgerDeletionFails = false

    func configureLedgerDeletionFailure(_ fails: Bool) {
        ledgerDeletionFails = fails
    }

    func configurePublication(generation: String) {
        publication = PublishedUsageSnapshot(syncGeneration: generation, fetchedAt: Date())
    }

    func configurePublishError(_ error: UsageSyncError?) {
        publishError = error
    }

    func configureFetchedSnapshot(_ snapshot: SyncedUsageSnapshot?) {
        fetchedSnapshot = snapshot
    }

    func configureAcknowledgementError(_ error: UsageSyncError?) {
        acknowledgementError = error
    }

    func configureReceipts(_ receipts: [UsageSyncDevice: ContinuityReceipt]) {
        receiptValues = receipts
    }

    func configureReceiptError(_ error: UsageSyncError?) {
        receiptError = error
    }

    func acknowledgementCount() -> Int {
        acknowledgementCalls
    }

    func successfullyAcknowledgedDevices() -> [UsageSyncDevice] {
        acknowledgedDevices
    }

    func revokedDeviceValues() -> [UsageSyncDevice] {
        revokedDevices
    }

    func didRevokeAll() -> Bool {
        revokedAll
    }

    func lastPublishedProviderSnapshots() -> [ProviderUsageSnapshot]? {
        publishedProviderSnapshots
    }

    func ensureSnapshotSubscriptionCount() -> Int {
        ensureSnapshotSubscriptionCalls
    }

    func publish(
        snapshot: UsageSnapshot?,
        planType: String,
        providerSnapshots: [ProviderUsageSnapshot]
    ) async throws -> PublishedUsageSnapshot {
        publishCount += 1
        if holdsNextPublish {
            holdsNextPublish = false
            await withCheckedContinuation { heldPublish = $0 }
        }
        if let publishError { throw publishError }
        publishedProviderSnapshots = providerSnapshots
        return publication
    }

    private(set) var publishCount = 0
    private var holdsNextPublish = false
    private var heldPublish: CheckedContinuation<Void, Never>?
    var isHoldingPublish: Bool { heldPublish != nil }

    /// The next publish does not finish until `releasePublish()`.
    func holdNextPublish() {
        holdsNextPublish = true
    }

    func releasePublish() {
        heldPublish?.resume()
        heldPublish = nil
    }

    func fetchLatest() async -> SyncedUsageSnapshot? {
        fetchedSnapshot
    }

    func acknowledge(
        snapshot: SyncedUsageSnapshot,
        from device: UsageSyncDevice
    ) async throws -> ContinuityReceipt {
        acknowledgementCalls += 1
        if let acknowledgementError { throw acknowledgementError }
        acknowledgedDevices.append(device)
        return ContinuityReceipt(
            device: device,
            syncGeneration: snapshot.syncGeneration ?? "",
            acknowledgedAt: Date()
        )
    }

    func fetchReceipts() async throws -> [UsageSyncDevice: ContinuityReceipt] {
        if let receiptError { throw receiptError }
        return receiptValues
    }

    func revokeAll() async -> Bool {
        revokedAll = true
        return true
    }

    func revoke(device: UsageSyncDevice) async -> Bool {
        revokedDevices.append(device)
        return true
    }

    func ensureSnapshotSubscription() async throws {
        ensureSnapshotSubscriptionCalls += 1
    }

    func deleteSnapshotSubscription() async -> Bool {
        true
    }

    func publishDeviceLedger(_ ledger: DeviceUsageLedger) async throws {
        publishedLedgerValues.append(ledger)
        ledgersByDevice[ledger.deviceID] = ledger
    }

    func fetchDeviceLedgers() async -> [DeviceUsageLedger] {
        ledgersByDevice.values.sorted { $0.deviceID < $1.deviceID }
    }

    func deleteDeviceLedger(deviceID: String) async -> Bool {
        guard !ledgerDeletionFails else { return false }
        ledgersByDevice[deviceID] = nil
        return true
    }
}
