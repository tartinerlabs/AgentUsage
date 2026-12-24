//
//  NotificationServiceTests.swift
//  AgentUsageTests
//

import Foundation
import Testing
import UserNotifications
@testable import AgentUsage
@testable import AgentUsageKit

@Suite("NotificationService")
struct NotificationServiceTests {
    @Test func permissionStatesMapToDeliverability() {
        #expect(SystemUserNotificationCenterClient.permissionState(for: .notDetermined) == .notDetermined)
        #expect(SystemUserNotificationCenterClient.permissionState(for: .denied) == .denied)
        #expect(SystemUserNotificationCenterClient.permissionState(for: .authorized) == .authorized)
        #expect(SystemUserNotificationCenterClient.permissionState(for: .provisional) == .authorized)
        #if os(iOS)
        #expect(SystemUserNotificationCenterClient.permissionState(for: .ephemeral) == .authorized)
        #endif
    }

    @Test func firstSnapshotAboveThresholdDoesNotAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)

        await service.checkThresholdCrossings(
            oldSnapshot: nil,
            newSnapshot: snapshot(session: 80)
        )

        #expect(await center.notifications().isEmpty)
    }

    @Test func cachedSnapshotCrossingAlertsAfterServiceRelaunch() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(3_600)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 20, sessionReset: reset),
            newSnapshot: snapshot(session: 30, sessionReset: reset)
        )

        let notifications = await center.notifications()
        #expect(notifications.map(\.title) == ["Claude Current session: 25%"])
    }

    @Test func jumpAcrossSeveralThresholdsAlertsOnlyForHighest() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(3_600)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 10, sessionReset: reset),
            newSnapshot: snapshot(session: 80, sessionReset: reset)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 10, sessionReset: reset),
            newSnapshot: snapshot(session: 80, sessionReset: reset)
        )

        let notifications = await center.notifications()
        #expect(notifications.map(\.title) == ["Claude Current session: 75%"])
    }

    @Test func repeatedCrossingDoesNotDuplicateAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(3_600)
        let oldSnapshot = snapshot(session: 20, sessionReset: reset)
        let newSnapshot = snapshot(session: 30, sessionReset: reset)

        await service.checkThresholdCrossings(oldSnapshot: oldSnapshot, newSnapshot: newSnapshot)
        await service.checkThresholdCrossings(oldSnapshot: oldSnapshot, newSnapshot: newSnapshot)

        #expect(await center.notifications().count == 1)
    }

    @Test func otherProvidersAlertWithTheirOwnLimitNames() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()
        let reset = now.addingTimeInterval(3 * 86_400 + 60)

        await service.checkThresholdCrossings(
            oldSnapshot: providerSnapshot(provider: .codex, utilization: 70, resetsAt: reset, type: .codexWeekly, now: now),
            newSnapshot: providerSnapshot(provider: .codex, utilization: 80, resetsAt: reset, type: .codexWeekly, now: now)
        )

        let notifications = await center.notifications()
        #expect(notifications.map(\.title) == ["Codex Weekly limit: 75%"])
        #expect(notifications.first?.body.hasPrefix("You've used 75% of your weekly limit. Resets in ") == true)
    }

    @Test func sameWindowNamesOnDifferentProvidersAlertSeparately() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()
        let reset = now.addingTimeInterval(86_400)

        for provider in [Provider.codex, .grok] {
            await service.checkThresholdCrossings(
                oldSnapshot: providerSnapshot(provider: provider, utilization: 40, resetsAt: reset, type: .codexWeekly, now: now),
                newSnapshot: providerSnapshot(provider: provider, utilization: 60, resetsAt: reset, type: .codexWeekly, now: now)
            )
        }

        #expect(await center.notifications().map(\.title) == [
            "Codex Weekly limit: 50%",
            "Grok Weekly limit: 50%",
        ])
    }

    @Test func snapshotComparisonNoLongerFiresResetAlerts() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(
                session: 95,
                sessionReset: Date().addingTimeInterval(-60)
            ),
            newSnapshot: snapshot(
                session: 10,
                sessionReset: Date().addingTimeInterval(3_600)
            )
        )

        #expect(await center.notifications().isEmpty)
    }

    @Test func nearLimitWindowSchedulesResetAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let resetsAt = now.addingTimeInterval(3_600)

        await service.armResetNotifications(
            from: [providerSnapshot(provider: .claude, utilization: 95, resetsAt: resetsAt, type: .session, now: now)],
            now: now
        )

        let notifications = await center.notifications()
        #expect(notifications.map(\.title) == ["Claude Current session reset"])
        #expect(notifications.first?.identifier == "reset.claude.session.2000003600")
        #expect(notifications.first?.triggerInterval == 3_600)
        #expect(await center.pendingIdentifiers() == ["reset.claude.session.2000003600"])
    }

    @Test func resetAlertSkipsBelowThresholdExpiredAndDisabled() async {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let future = now.addingTimeInterval(3_600)

        let below = RecordingUserNotificationCenterClient()
        await makeService(
            center: below,
            settings: NotificationSettings()
        ).armResetNotifications(
            from: [providerSnapshot(provider: .claude, utilization: 80, resetsAt: future, type: .session, now: now)],
            now: now
        )
        #expect(await below.notifications().isEmpty)

        let expired = RecordingUserNotificationCenterClient()
        await makeService(
            center: expired,
            settings: NotificationSettings()
        ).armResetNotifications(
            from: [providerSnapshot(
                provider: .codex,
                utilization: 100,
                resetsAt: now.addingTimeInterval(-60),
                type: .codexFiveHour,
                now: now
            )],
            now: now
        )
        #expect(await expired.notifications().isEmpty)

        let disabled = RecordingUserNotificationCenterClient()
        await makeService(
            center: disabled,
            settings: NotificationSettings(notifyOnReset: false)
        ).armResetNotifications(
            from: [providerSnapshot(provider: .claude, utilization: 95, resetsAt: future, type: .session, now: now)],
            now: now
        )
        #expect(await disabled.notifications().isEmpty)
    }

    @Test func rearmingKeepsDueResetAlertsAfterWindowReset() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let dueReset = now.addingTimeInterval(30)
        let nextPeriod = now.addingTimeInterval(5 * 3_600)
        let firstSnapshot = providerSnapshot(
            provider: .codex,
            utilization: 100,
            resetsAt: dueReset,
            type: .codexFiveHour,
            now: now
        )

        await service.armResetNotifications(from: [firstSnapshot], now: now)
        await service.armResetNotifications(from: [firstSnapshot], now: now)
        #expect(await center.notifications().count == 1)

        await service.armResetNotifications(
            from: [providerSnapshot(
                provider: .codex,
                utilization: 10,
                resetsAt: nextPeriod,
                type: .codexFiveHour,
                now: now
            )],
            now: now
        )

        #expect(await center.pendingIdentifiers() == ["reset.codex.codexFiveHour.2000000030"])
        #expect(await center.removedIdentifiers().isEmpty)
    }

    @Test func rearmingCancelsRecoveredWindowsStillFarFromReset() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let laterReset = now.addingTimeInterval(3_600)
        await service.armResetNotifications(
            from: [providerSnapshot(
                provider: .claude,
                utilization: 95,
                resetsAt: laterReset,
                type: .session,
                now: now
            )],
            now: now
        )

        await service.armResetNotifications(
            from: [providerSnapshot(
                provider: .claude,
                utilization: 40,
                resetsAt: laterReset,
                type: .session,
                now: now
            )],
            now: now
        )

        #expect(await center.pendingIdentifiers().isEmpty)
        #expect(await center.removedIdentifiers() == ["reset.claude.session.2000003600"])
    }

    @Test func grokWeeklyNearLimitSchedulesResetAlerts() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)

        await service.armResetNotifications(
            from: [providerSnapshot(
                provider: .grok,
                utilization: 100,
                resetsAt: now.addingTimeInterval(3_600),
                type: .grokWeekly,
                now: now
            )],
            now: now
        )

        #expect(await center.pendingIdentifiers() == ["reset.grok.grokWeekly.2000003600"])
    }

    @Test func resetAlertBodiesKeepProviderNamesAndSayLimitOnce() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let resetsAt = now.addingTimeInterval(3_600)
        let codex = ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                UsageWindow(utilization: 95, resetsAt: resetsAt, windowType: .codexWeekly),
                UsageWindow(
                    utilization: 95,
                    resetsAt: resetsAt,
                    windowID: "codex.review.weekly",
                    displayName: "Code review weekly limit",
                    totalDuration: 604_800
                ),
                UsageWindow(
                    utilization: 100,
                    resetsAt: resetsAt,
                    windowID: "codex.model.codex_spark.five_hour",
                    displayName: "GPT-5.3-Codex-Spark 5-hour limit",
                    totalDuration: 18_000,
                    scope: UsageWindowScope(model: "GPT-5.3-Codex-Spark")
                ),
            ],
            fetchedAt: now
        )
        let antigravity = ProviderUsageSnapshot(
            provider: .antigravity,
            windows: [
                UsageWindow(
                    utilization: 92,
                    resetsAt: resetsAt,
                    windowID: "antigravity.api",
                    displayName: "API usage",
                    totalDuration: 0
                ),
            ],
            fetchedAt: now
        )

        await service.armResetNotifications(
            from: [
                providerSnapshot(provider: .claude, utilization: 95, resetsAt: resetsAt, type: .session, now: now),
                codex,
                antigravity,
            ],
            now: now
        )

        #expect(await center.notifications().map(\.body) == [
            "Your current session limit has reset.",
            "Your weekly limit has reset.",
            "Your code review weekly limit has reset.",
            "Your GPT-5.3-Codex-Spark 5-hour limit has reset.",
            "Your API usage limit has reset.",
        ])
    }

    @Test func extraUsageAlertsOncePerActivation() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: sessionSettings(.off)
        )
        let reset = Date().addingTimeInterval(3_600)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 80, sessionReset: reset),
            newSnapshot: snapshot(session: 101, sessionReset: reset)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 101, sessionReset: reset),
            newSnapshot: snapshot(session: 105, sessionReset: reset)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 105, sessionReset: reset),
            newSnapshot: snapshot(session: 80, sessionReset: reset)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 80, sessionReset: reset),
            newSnapshot: snapshot(session: 101, sessionReset: reset)
        )

        #expect(
            await center.notifications().map(\.title)
                == ["Claude Extra Usage Started", "Claude Extra Usage Started"]
        )
    }

    @Test func firstSnapshotWithExtraUsageDoesNotAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: sessionSettings(.off)
        )

        await service.checkThresholdCrossings(
            oldSnapshot: nil,
            newSnapshot: snapshot(session: 101)
        )

        #expect(await center.notifications().isEmpty)
    }

    @Test func disabledNotificationTypesDoNotAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: sessionSettings(.off, notifyExtraUsage: false)
        )

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 20),
            newSnapshot: snapshot(session: 101)
        )

        #expect(await center.notifications().isEmpty)
    }

    @Test func testNotificationSendsImmediatelyAfterPermissionGrant() async {
        let center = RecordingUserNotificationCenterClient(
            permissionState: .notDetermined,
            grantsPermission: true
        )
        let service = makeService(center: center)

        let result = await service.sendTestNotification()

        #expect(result == .sent)
        #expect(await center.permissionRequestCount() == 1)
        #expect(await center.notifications().map(\.title) == ["Test Notification"])
        #expect(await center.notifications().first?.triggerInterval == nil)
    }

    @Test func alertLevelIncludesEveryHigherLevel() {
        #expect(AlertLevel.off.thresholds.isEmpty)
        #expect(AlertLevel.atLimit.thresholds == [100])
        #expect(AlertLevel.from75.thresholds == [75, 100])
        #expect(AlertLevel.from50.thresholds == [50, 75, 100])
        #expect(AlertLevel.from25.thresholds == [25, 50, 75, 100])
    }

    @Test func eachLimitAlertsFromItsOwnLevel() async {
        let center = RecordingUserNotificationCenterClient()
        var settings = NotificationSettings()
        settings[.codex, "codexFiveHour"] = .atLimit
        settings[.codex, "codexWeekly"] = .from50
        let service = makeService(center: center, settings: settings)
        let now = Date()
        let reset = now.addingTimeInterval(3_600)
        func codex(_ fiveHour: Double, _ week: Double) -> ProviderUsageSnapshot {
            ProviderUsageSnapshot(
                provider: .codex,
                windows: [
                    UsageWindow(utilization: fiveHour, resetsAt: reset, windowType: .codexFiveHour),
                    UsageWindow(utilization: week, resetsAt: reset, windowType: .codexWeekly),
                ],
                fetchedAt: now
            )
        }

        await service.checkThresholdCrossings(oldSnapshot: codex(20, 20), newSnapshot: codex(80, 40))
        #expect(await center.notifications().isEmpty)

        await service.checkThresholdCrossings(oldSnapshot: codex(80, 40), newSnapshot: codex(100, 60))
        #expect(await center.notifications().map(\.title) == [
            "Codex 5-hour limit: 100%",
            "Codex Weekly limit: 50%",
        ])
    }

    @Test func limitThatIsOffStaysSilentWhenItResets() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center, settings: sessionSettings(.off))
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let resetsAt = now.addingTimeInterval(3_600)

        await service.armResetNotifications(
            from: [
                providerSnapshot(provider: .claude, utilization: 95, resetsAt: resetsAt, type: .session, now: now),
                providerSnapshot(provider: .codex, utilization: 95, resetsAt: resetsAt, type: .codexFiveHour, now: now),
            ],
            now: now
        )

        #expect(await center.pendingIdentifiers() == ["reset.codex.codexFiveHour.2000003600"])
    }

    @Test func turningALimitOffCancelsAnAlertThatIsAboutToFire() async {
        let center = RecordingUserNotificationCenterClient()
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let snapshot = providerSnapshot(
            provider: .claude, utilization: 95, resetsAt: now.addingTimeInterval(40), type: .session, now: now
        )

        await makeService(center: center).armResetNotifications(from: [snapshot], now: now)
        #expect(await center.pendingIdentifiers().count == 1)

        await makeService(center: center, settings: sessionSettings(.off)).armResetNotifications(from: [snapshot], now: now)
        #expect(await center.pendingIdentifiers().isEmpty)
    }

    @Test func settingsRoundTripThroughInjectedDefaults() {
        let testDefaults = TestUserDefaults()
        var expected = NotificationSettings(notifyOnReset: false, notifyExtraUsage: false)
        expected[.claude, "opus"] = .from50
        expected[.codex, "codexFiveHour"] = .off

        expected.save(defaults: testDefaults.defaults)

        #expect(NotificationSettings.load(defaults: testDefaults.defaults) == expected)
    }

    @Test func settingsFromEarlierVersionsKeepTheirSwitches() throws {
        let json = """
        {"thresholds":[25,50,75,100],"notifySession":true,"notifyOpus":true,"notifySonnet":true,
        "notifyDesign":true,"notifyFable":true,"notifyOnReset":false,"notifyExtraUsage":true}
        """
        let settings = try JSONDecoder().decode(NotificationSettings.self, from: Data(json.utf8))

        #expect(!settings.notifyOnReset)
        #expect(settings.notifyExtraUsage)
        #expect(settings[.claude, "session"] == .from25)
    }

    private func makeService(
        center: RecordingUserNotificationCenterClient,
        settings: NotificationSettings = NotificationSettings()
    ) -> NotificationService {
        NotificationService(
            notificationCenter: center,
            settingsProvider: { settings }
        )
    }

    /// Settings with one level for Claude's session limit, the window `snapshot(session:)` moves.
    private func sessionSettings(_ level: AlertLevel, notifyExtraUsage: Bool = true) -> NotificationSettings {
        var settings = NotificationSettings(notifyExtraUsage: notifyExtraUsage)
        settings[.claude, "session"] = level
        return settings
    }

    private func providerSnapshot(
        provider: Provider,
        utilization: Double,
        resetsAt: Date,
        type: UsageWindowType,
        now: Date
    ) -> ProviderUsageSnapshot {
        ProviderUsageSnapshot(
            provider: provider,
            windows: [
                UsageWindow(utilization: utilization, resetsAt: resetsAt, windowType: type)
            ],
            fetchedAt: now
        )
    }

    private func snapshot(
        session: Double,
        sessionReset: Date = Date().addingTimeInterval(3_600)
    ) -> ProviderUsageSnapshot {
        ClaudeAPIService.providerSnapshot(from: UsageSnapshot(
            session: UsageWindow(
                utilization: session,
                resetsAt: sessionReset,
                windowType: .session
            ),
            opus: UsageWindow(
                utilization: 0,
                resetsAt: Date().addingTimeInterval(7_200),
                windowType: .opus
            ),
            sonnet: nil,
            fetchedAt: Date()
        ))
    }
}

private actor RecordingUserNotificationCenterClient: UserNotificationCenterClient {
    struct RecordedNotification: Equatable, Sendable {
        let identifier: String
        let title: String
        let body: String
        let triggerInterval: TimeInterval?
    }

    private var currentPermissionState: NotificationPermissionState
    private let grantsPermission: Bool
    private var requests: [RecordedNotification] = []
    private var pending: [String: RecordedNotification] = [:]
    private var removed: [String] = []
    private var requestCount = 0

    init(
        permissionState: NotificationPermissionState = .authorized,
        grantsPermission: Bool = true
    ) {
        self.currentPermissionState = permissionState
        self.grantsPermission = grantsPermission
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        requestCount += 1
        currentPermissionState = grantsPermission ? .authorized : .denied
        return grantsPermission
    }

    func permissionState() async -> NotificationPermissionState {
        currentPermissionState
    }

    func add(_ request: UNNotificationRequest) async throws {
        let triggerInterval = (request.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval
        let recorded = RecordedNotification(
            identifier: request.identifier,
            title: request.content.title,
            body: request.content.body,
            triggerInterval: triggerInterval
        )
        requests.append(recorded)
        if request.trigger != nil {
            pending[request.identifier] = recorded
        }
    }

    func pendingNotificationIdentifiers() async -> [String] {
        Array(pending.keys)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) async {
        removed.append(contentsOf: identifiers)
        for identifier in identifiers {
            pending.removeValue(forKey: identifier)
        }
    }

    func notifications() -> [RecordedNotification] {
        requests
    }

    func pendingIdentifiers() -> [String] {
        Array(pending.keys)
    }

    func removedIdentifiers() -> [String] {
        removed
    }

    func permissionRequestCount() -> Int {
        requestCount
    }
}
