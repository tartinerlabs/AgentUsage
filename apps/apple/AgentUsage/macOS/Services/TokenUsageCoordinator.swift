//
//  TokenUsageCoordinator.swift
//  AgentUsage
//

#if os(macOS)
import Foundation
import AgentUsageKit
import OSLog
import SwiftData

struct TokenUsageRefreshUpdate {
    let snapshot: TokenUsageSnapshot
    /// Empty for the direct-service fallback, which leaves the existing period cache unchanged.
    let periodSummaries: [UsagePeriod: TokenUsageSummary]
    let selectedPeriodSummary: TokenUsageSummary?
}

@MainActor
protocol TokenUsageCoordinating {
    func refresh(selectedPeriod: UsagePeriod) async throws -> TokenUsageRefreshUpdate
    func summary(for period: UsagePeriod) async throws -> TokenUsageSummary
    /// Claude's daily token cost for the last `days` days, oldest first.
    func dailyTokenPoints(days: Int) async throws -> [DailyTokenPoint]
    func providerDetails(using snapshot: TokenUsageSnapshot?) async -> [Provider: ProviderDetail]
    /// The year in review across every enabled provider with local logs, or `nil` when
    /// that year has no usage. `includeClaude` adds the persisted Claude Code history.
    func wrappedSummary(year: Int, includeClaude: Bool) async throws -> WrappedSummary?
}

/// Coordinates local-log imports and SwiftData queries without owning observable UI state.
@MainActor
final class TokenUsageCoordinator: TokenUsageCoordinating {
    static let costModelRepricedVersionKey = "costModelRepricedVersion"
    static let lastCleanupDateKey = "lastTokenCleanupDate"
    static let lastZeroCostRecalcDateKey = "lastZeroCostRecalcDate"
    static let effortMetadataImportedVersionKey = "effortMetadataImportedVersion"
    static let costModelVersion = 3
    static let effortMetadataVersion = 2
    static let effortHistoryRetentionMonths = 13

    private let tokenService: (any TokenUsageServiceProtocol)?
    private let tokenRepository: TokenUsageRepository?
    private let tokenQuerier: TokenUsageQuerier?
    private let defaults: UserDefaults
    private let now: () -> Date

    init(
        tokenService: (any TokenUsageServiceProtocol)?,
        modelContext: ModelContext? = nil,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = { Date() }
    ) {
        self.tokenService = tokenService
        self.tokenRepository = modelContext.map { TokenUsageRepository(modelContext: $0) }
        self.tokenQuerier = modelContext.map { TokenUsageQuerier(modelContainer: $0.container) }
        self.defaults = defaults
        self.now = now
    }

    func refresh(selectedPeriod: UsagePeriod) async throws -> TokenUsageRefreshUpdate {
        if let tokenRepository, let tokenService {
            return try await refreshPersistedUsage(
                repository: tokenRepository,
                service: tokenService,
                selectedPeriod: selectedPeriod
            )
        }

        guard let tokenService else {
            throw TokenUsageError.repositoryUnavailable
        }

        do {
            return TokenUsageRefreshUpdate(
                snapshot: try await tokenService.fetchUsage(),
                periodSummaries: [:],
                selectedPeriodSummary: nil
            )
        } catch {
            throw TokenUsageError.fileReadError(error)
        }
    }

    func summary(for period: UsagePeriod) async throws -> TokenUsageSummary {
        if let tokenQuerier {
            return try await tokenQuerier.fetchSummary(for: period)
        }
        if let tokenRepository {
            return try await tokenRepository.fetchSummary(for: period)
        }
        throw TokenUsageError.repositoryUnavailable
    }

    func wrappedSummary(year: Int, includeClaude: Bool) async throws -> WrappedSummary? {
        var builder = WrappedSummary.Builder(year: year)
        if includeClaude, let tokenQuerier {
            builder = try await tokenQuerier.fetchWrappedBuilder(year: year)
        }
        if let tokenService {
            builder = await tokenService.addExtraProviderUsage(to: builder)
        }
        return builder.build()
    }

    func dailyTokenPoints(days: Int) async throws -> [DailyTokenPoint] {
        if let tokenQuerier {
            return try await tokenQuerier.fetchDailyTokenPoints(days: days)
        }
        if let tokenRepository {
            return try await tokenRepository.fetchDailyTokenPoints(days: days)
        }
        throw TokenUsageError.repositoryUnavailable
    }

    func providerDetails(using snapshot: TokenUsageSnapshot?) async -> [Provider: ProviderDetail] {
        var details: [Provider: ProviderDetail] = [:]
        let currentDate = now()

        if let tokenService {
            let since = Calendar.current.date(byAdding: .day, value: -30, to: currentDate) ?? currentDate
            details = await tokenService.fetchExtraProviderDetails(since: since)
        }

        if let snapshot {
            let points = (try? await tokenQuerier?.fetchDailyTokenPoints(days: 30)) ?? []
            let yesterdayPoint = points.count >= 2 ? points[points.count - 2] : nil
            details[.claude] = ProviderDetail(
                today: snapshot.today,
                yesterday: TokenUsageSummary(
                    tokens: TokenCount(
                        inputTokens: yesterdayPoint?.tokens ?? 0,
                        outputTokens: 0,
                        cacheCreationTokens: 0,
                        cacheReadTokens: 0
                    ),
                    costUSD: yesterdayPoint?.costUSD ?? 0,
                    period: .today
                ),
                last30Days: snapshot.last30Days,
                byModel: snapshot.byModel,
                dailyCosts: points.map(\.costUSD),
                lastUsedAt: snapshot.lastUsedAt
            )
        }

        // Pull the full retained request history before collapsing to sessions.
        // Period membership is based on each session's latest activity, while its
        // dominant effort uses all requests still retained in the local cache.
        let effortSince = Calendar.current.date(
            byAdding: .month,
            value: -Self.effortHistoryRetentionMonths,
            to: currentDate
        ) ?? currentDate
        // Claude's sessions come collapsed from the effort rollup; other providers' samples are
        // collapsed here the same way.
        var effortSessions: [EffortSessionSummary] = []
        if let tokenQuerier,
           let claudeSessions = try? await tokenQuerier.fetchEffortSessionSummaries(since: effortSince) {
            effortSessions.append(contentsOf: claudeSessions)
        }
        var extraSamples: [EffortUsageSample] = []
        if let tokenService {
            extraSamples = await tokenService.fetchExtraProviderEffortSamples(since: effortSince)
            effortSessions.append(contentsOf: EffortUsageAggregator.sessionSummaries(from: extraSamples))
        }

        let effortSummaries = EffortUsageAggregator.summaries(
            fromSessions: effortSessions,
            now: currentDate
        )
        var latestActivity: [Provider: Date] = [:]
        let activity = effortSessions.map { ($0.provider, $0.latestTimestamp) }
            + extraSamples.map { ($0.provider, $0.timestamp) }
        for (provider, timestamp) in activity {
            latestActivity[provider] = latestActivity[provider].map { max($0, timestamp) } ?? timestamp
        }
        for (provider, summaries) in effortSummaries {
            let existing = details[provider]
            let emptyToday = TokenUsageSummary(tokens: .zero, costUSD: 0, period: .today)
            details[provider] = ProviderDetail(
                today: existing?.today ?? emptyToday,
                yesterday: existing?.yesterday ?? emptyToday,
                last30Days: existing?.last30Days
                    ?? TokenUsageSummary(tokens: .zero, costUSD: 0, period: .last30Days),
                byModel: existing?.byModel ?? [:],
                dailyCosts: existing?.dailyCosts ?? [],
                effortSummaries: summaries,
                hasTokenUsage: existing?.hasTokenUsage ?? false,
                lastUsedAt: [existing?.lastUsedAt, latestActivity[provider]].compactMap { $0 }.max()
            )
        }

        return details
    }

    private func refreshPersistedUsage(
        repository: TokenUsageRepository,
        service: any TokenUsageServiceProtocol,
        selectedPeriod: UsagePeriod
    ) async throws -> TokenUsageRefreshUpdate {
        // Before any import, so increments never land on rollups that a rebuild then replaces.
        // A failure leaves the rollups marked stale, and reads fall back to raw rows.
        do {
            try await repository.ensureRollupsCurrent()
        } catch {
            Logger.tokenUsage.error("Failed to rebuild token rollups: \(error)")
        }

        let requiresEffortBackfill = defaults.integer(forKey: Self.effortMetadataImportedVersionKey)
            < Self.effortMetadataVersion
        if requiresEffortBackfill {
            do {
                try repository.resetImportedFileStatesForMetadataBackfill()
            } catch {
                throw TokenUsageError.swiftDataError(error)
            }
        }

        let fileStates: [String: TokenUsageService.FileState]
        do {
            fileStates = try repository.getAllFileStates()
        } catch {
            throw TokenUsageError.swiftDataError(error)
        }

        let parsedResults: [URL: TokenUsageService.IncrementalParseResult]
        do {
            parsedResults = try await service.fetchParsedEntries(fileStates: fileStates)
        } catch {
            throw TokenUsageError.fileReadError(error)
        }

        for (fileURL, result) in parsedResults {
            do {
                try await repository.importEntries(
                    result.entries,
                    forFile: fileURL,
                    newByteOffset: result.newByteOffset,
                    newFileSize: result.newFileSize,
                    newModified: result.newModified
                )
            } catch {
                throw TokenUsageError.swiftDataError(error)
            }
        }

        await performMaintenance(repository: repository)

        let snapshot: TokenUsageSnapshot
        do {
            if let tokenQuerier {
                snapshot = try await tokenQuerier.fetchSnapshot()
            } else {
                snapshot = try await repository.fetchSnapshot()
            }
        } catch {
            throw TokenUsageError.swiftDataError(error)
        }

        if requiresEffortBackfill {
            defaults.set(
                Self.effortMetadataVersion,
                forKey: Self.effortMetadataImportedVersionKey
            )
        }

        var summaries: [UsagePeriod: TokenUsageSummary] = [
            .today: snapshot.today,
            .last30Days: snapshot.last30Days,
        ]
        let selectedSummary: TokenUsageSummary?
        if selectedPeriod == .today {
            selectedSummary = snapshot.today
        } else if selectedPeriod == .last30Days {
            selectedSummary = snapshot.last30Days
        } else {
            selectedSummary = try? await summary(for: selectedPeriod)
            if let selectedSummary {
                summaries[selectedPeriod] = selectedSummary
            }
        }

        return TokenUsageRefreshUpdate(
            snapshot: snapshot,
            periodSummaries: summaries,
            selectedPeriodSummary: selectedSummary
        )
    }

    private func performMaintenance(repository: TokenUsageRepository) async {
        if shouldRunMaintenance(key: Self.lastCleanupDateKey) {
            try? await repository.cleanupOldEntries()
            defaults.set(now().timeIntervalSince1970, forKey: Self.lastCleanupDateKey)
        }

        if shouldRunMaintenance(key: Self.lastZeroCostRecalcDateKey) {
            _ = try? await repository.recalculateZeroCostEntries()
            defaults.set(now().timeIntervalSince1970, forKey: Self.lastZeroCostRecalcDateKey)
        }

        if defaults.integer(forKey: Self.costModelRepricedVersionKey) < Self.costModelVersion {
            _ = try? await repository.recalculateAllCosts()
            defaults.set(Self.costModelVersion, forKey: Self.costModelRepricedVersionKey)
        }
    }

    private func shouldRunMaintenance(key: String) -> Bool {
        let lastRun = defaults.double(forKey: key)
        guard lastRun > 0 else { return true }
        return now().timeIntervalSince1970 - lastRun >= 24 * 60 * 60
    }
}
#endif
