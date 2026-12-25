import Foundation
import Testing
@testable import AgentUsageKit

@Suite("WidgetDataStorage")
struct WidgetDataStorageTests {
    @Test func providerOnlyPayloadRoundTripsAndRemovesStaleClaudeCache() throws {
        let fixture = try StorageFixture()
        defer { fixture.clear() }
        let legacy = Self.claudeSnapshot()
        #expect(fixture.storage.save(legacy))
        #expect(fixture.storage.load() != nil)

        let codex = Self.providerSnapshot(provider: .codex, windowType: .codexFiveHour)
        #expect(fixture.storage.save([codex]))

        let loaded = fixture.storage.loadProviderSnapshots()
        #expect(loaded.map(\.provider) == [.codex])
        #expect(fixture.storage.load() == nil)
        #expect(fixture.defaults.data(forKey: WidgetDataStorage.snapshotKey) == nil)
    }

    /// Another Mac shared current Claude limits beside Codex limits it read days ago.
    @Test func sharedPayloadDoesNotReplaceLimitsReadLater() {
        let now = Date()
        func reading(_ provider: Provider, _ utilization: Double, daysAgo: Double) -> ProviderUsageSnapshot {
            let fetchedAt = now.addingTimeInterval(-daysAgo * 86_400)
            let window = UsageWindow(utilization: utilization, resetsAt: fetchedAt.addingTimeInterval(3_600), windowType: .codexWeekly)
            return ProviderUsageSnapshot(provider: provider, windows: [window], fetchedAt: fetchedAt)
        }
        let shared = WidgetUsagePayload(providerSnapshots: [reading(.claude, 30, daysAgo: 0), reading(.codex, 80, daysAgo: 3)])
        let cached = [reading(.claude, 20, daysAgo: 1), reading(.codex, 60, daysAgo: 1), reading(.grok, 50, daysAgo: 1)]

        let kept = shared.keepingNewerLimits(from: cached)

        #expect(kept.providerSnapshots.map(\.provider) == [.claude, .codex], "Grok is no longer shared")
        #expect(kept.providerSnapshots.compactMap { $0.windows.first?.percentUsed } == [30, 60])
    }

    /// The last Mac to share may not know about the banked resets that another one reported.
    @Test func sharedPayloadKeepsKnownBankedResets() {
        let now = Date()
        func claude(_ resets: RateLimitResetCredits?) -> ProviderUsageSnapshot {
            let window = UsageWindow(utilization: 60, resetsAt: now.addingTimeInterval(123 * 3_600), windowType: .opus)
            return ProviderUsageSnapshot(provider: .claude, windows: [window], rateLimitResetCredits: resets, fetchedAt: now)
        }
        func report(_ count: Int, minutesAgo: Double) -> RateLimitResetCredits {
            let expiries = Array(repeating: now.addingTimeInterval(3 * 3_600), count: count)
            return RateLimitResetCredits(
                availableCount: count, expirations: expiries, weeklyExpirations: expiries,
                checkedAt: now.addingTimeInterval(-minutesAgo * 60)
            )
        }
        func kept(_ shared: RateLimitResetCredits?, _ cached: RateLimitResetCredits?) -> UsageWindow? {
            WidgetUsagePayload(providerSnapshots: [claude(shared)]).keepingNewerLimits(from: [claude(cached)])
                .providerSnapshots.first?.windows.first
        }
        #expect(kept(nil, report(1, minutesAgo: 60))?.resetToUseBy(at: now) != nil, "as in the app")
        #expect(kept(report(0, minutesAgo: 5), report(1, minutesAgo: 60))?.resetToUseBy(at: now) == nil, "used since")
        #expect(kept(nil, report(1, minutesAgo: 25 * 60))?.resetToUseBy(at: now) == nil, "too old to say")
    }

    @Test func multipleProvidersAndCustomWindowMetadataRoundTrip() throws {
        let fixture = try StorageFixture()
        defer { fixture.clear() }
        let reset = Date().addingTimeInterval(31 * 24 * 3_600)
        let antigravity = ProviderUsageSnapshot(
            provider: .antigravity,
            windows: [
                UsageWindow(
                    utilization: 37.5,
                    resetsAt: reset,
                    windowID: "antigravity.total",
                    displayName: "Total usage",
                    totalDuration: 31 * 24 * 3_600,
                    scope: UsageWindowScope(model: "auto")
                ),
            ],
            extraUsage: ExtraUsageCost(used: 12, limit: 50, currencyCode: "USD"),
            fetchedAt: Date()
        )
        let claude = ProviderUsageSnapshot(claude: Self.claudeSnapshot())
        let codex = Self.providerSnapshot(provider: .codex, windowType: .codexWeekly)

        // Storage normalizes to Provider.allCases order, independent of input order.
        #expect(fixture.storage.save([antigravity, codex, claude]))
        let loaded = fixture.storage.loadProviderSnapshots()

        #expect(loaded.map(\.provider) == [.claude, .codex, .antigravity])
        let loadedAntigravity = try #require(loaded.first { $0.provider == .antigravity })
        let window = try #require(loadedAntigravity.windows.first)
        #expect(window.windowID.rawValue == "antigravity.total")
        #expect(window.displayName == "Total usage")
        #expect(window.totalDuration == 31 * 24 * 3_600)
        #expect(window.scope?.model == "auto")
        #expect(loadedAntigravity.extraUsage?.used == 12)
    }

    @Test func payloadWithRemovedProviderKeepsKnownProviders() throws {
        let fixture = try StorageFixture()
        defer { fixture.clear() }
        #expect(fixture.storage.save([Self.providerSnapshot(provider: .codex, windowType: .codexFiveHour)]))

        // An older build wrote a Cursor snapshot next to Codex.
        let data = try #require(fixture.defaults.data(forKey: WidgetDataStorage.payloadKey))
        var payload = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var snapshots = try #require(payload["providerSnapshots"] as? [[String: Any]])
        var removed = try #require(snapshots.first)
        removed["provider"] = "cursor"
        snapshots.append(removed)
        payload["providerSnapshots"] = snapshots
        fixture.defaults.set(
            try JSONSerialization.data(withJSONObject: payload),
            forKey: WidgetDataStorage.payloadKey
        )

        #expect(fixture.storage.loadProviderSnapshots().map(\.provider) == [.codex])
    }

    @Test func legacyUsageSnapshotLoadsAsClaudeProvider() throws {
        let fixture = try StorageFixture()
        defer { fixture.clear() }
        let legacy = Self.claudeSnapshot()
        fixture.defaults.set(
            try JSONEncoder().encode(legacy),
            forKey: WidgetDataStorage.snapshotKey
        )

        let payload = try #require(fixture.storage.loadPayload())
        #expect(payload.providerSnapshots.map(\.provider) == [.claude])
        #expect(payload.providerSnapshots.first?.windows.map(\.windowID.rawValue) == ["session", "opus"])
    }

    @Test func modernClaudeSnapshotWinsOverLegacyBridge() throws {
        let legacy = Self.claudeSnapshot(sessionUtilization: 10)
        let modern = ProviderUsageSnapshot(
            provider: .claude,
            windows: [
                UsageWindow(
                    utilization: 88,
                    resetsAt: Date().addingTimeInterval(3_600),
                    windowType: .session
                ),
            ],
            fetchedAt: Date()
        )

        let payload = WidgetUsagePayload(snapshot: legacy, providerSnapshots: [modern])

        #expect(payload.providerSnapshots.count == 1)
        #expect(payload.snapshot(for: .claude)?.windows.first?.utilization == 88)
    }

    @Test func payloadSkipsSnapshotsForRemovedProviders() throws {
        let modern = ProviderUsageSnapshot(
            provider: .claude,
            windows: [UsageWindow(utilization: 42, resetsAt: Date().addingTimeInterval(3_600), windowType: .session)],
            fetchedAt: Date()
        )
        let encoded = try JSONEncoder().encode(WidgetUsagePayload(snapshot: nil, providerSnapshots: [modern]))
        var json = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var snapshots = try #require(json["providerSnapshots"] as? [[String: Any]])
        var removed = try #require(snapshots.first)
        removed["provider"] = "gemini"
        snapshots.append(removed)
        json["providerSnapshots"] = snapshots

        let payload = try JSONDecoder().decode(
            WidgetUsagePayload.self,
            from: JSONSerialization.data(withJSONObject: json)
        )

        #expect(payload.providerSnapshots.map(\.provider) == [.claude])
    }

    @Test func corruptModernPayloadFallsBackToLegacySnapshot() throws {
        let fixture = try StorageFixture()
        defer { fixture.clear() }
        fixture.defaults.set(Data("not-json".utf8), forKey: WidgetDataStorage.payloadKey)
        fixture.defaults.set(
            try JSONEncoder().encode(Self.claudeSnapshot()),
            forKey: WidgetDataStorage.snapshotKey
        )

        #expect(fixture.storage.loadProviderSnapshots().map(\.provider) == [.claude])
    }

    @Test func clearRemovesModernAndLegacyPayloads() throws {
        let fixture = try StorageFixture()
        defer { fixture.clear() }
        #expect(fixture.storage.save([Self.providerSnapshot(provider: .codex, windowType: .codexFiveHour)]))
        fixture.defaults.set(Data([0x1]), forKey: WidgetDataStorage.snapshotKey)

        fixture.storage.clear()

        #expect(fixture.defaults.data(forKey: WidgetDataStorage.payloadKey) == nil)
        #expect(fixture.defaults.data(forKey: WidgetDataStorage.snapshotKey) == nil)
        #expect(fixture.storage.loadPayload() == nil)
    }

    @Test func connectionRevokedFlagRoundTrips() throws {
        let fixture = try StorageFixture()
        defer { fixture.clear() }
        #expect(!fixture.storage.isConnectionRevoked)

        fixture.storage.setConnectionRevoked(true)
        #expect(fixture.storage.isConnectionRevoked)
        #expect(fixture.defaults.bool(forKey: WidgetDataStorage.connectionRevokedKey))

        fixture.storage.setConnectionRevoked(false)
        #expect(!fixture.storage.isConnectionRevoked)
    }

    @Test func proUnlockedFlagDefaultsToLockedAndRoundTrips() throws {
        let fixture = try StorageFixture()
        defer { fixture.clear() }
        #expect(!fixture.storage.isProUnlocked)

        fixture.storage.setProUnlocked(true)
        #expect(fixture.storage.isProUnlocked)
        #expect(fixture.defaults.bool(forKey: WidgetDataStorage.proUnlockedKey))

        fixture.storage.setProUnlocked(false)
        #expect(!fixture.storage.isProUnlocked)
    }

    private static func claudeSnapshot(sessionUtilization: Double = 20) -> UsageSnapshot {
        let now = Date()
        return UsageSnapshot(
            session: UsageWindow(
                utilization: sessionUtilization,
                resetsAt: now.addingTimeInterval(3_600),
                windowType: .session
            ),
            opus: UsageWindow(
                utilization: 30,
                resetsAt: now.addingTimeInterval(7_200),
                windowType: .opus
            ),
            sonnet: nil,
            fetchedAt: now
        )
    }

    private static func providerSnapshot(
        provider: Provider,
        windowType: UsageWindowType
    ) -> ProviderUsageSnapshot {
        ProviderUsageSnapshot(
            provider: provider,
            windows: [
                UsageWindow(
                    utilization: 42,
                    resetsAt: Date().addingTimeInterval(3_600),
                    windowType: windowType
                ),
            ],
            fetchedAt: Date()
        )
    }
}

private struct StorageFixture {
    let suiteName: String
    let defaults: UserDefaults
    let storage: WidgetDataStorage

    init(test: String = #function) throws {
        suiteName = "WidgetDataStorageTests.\(test)"
        defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        storage = WidgetDataStorage(suiteName: suiteName)
    }

    func clear() {
        defaults.removePersistentDomain(forName: suiteName)
    }
}
