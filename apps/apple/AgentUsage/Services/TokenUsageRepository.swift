//
//  TokenUsageRepository.swift
//  AgentUsage
//

#if os(macOS)
import Foundation
import AgentUsageKit
import SwiftData

/// Background actor for querying token usage data (non-blocking aggregations)
actor TokenUsageQuerier {
    private let modelContainer: ModelContainer
    /// Created on first use, inside the actor. See `TokenUsageImporter` for why this isn't a `@ModelActor`.
    private lazy var modelContext = ModelContext(modelContainer)

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    /// Fetch aggregated summary for a period
    func fetchSummary(for period: UsagePeriod) throws -> TokenUsageSummary {
        let startDate = period.startDate
        let descriptor = FetchDescriptor<TokenLogEntry>(
            predicate: #Predicate { $0.timestamp >= startDate }
        )

        let entries = try modelContext.fetch(descriptor)

        var totalTokens = TokenCount.zero
        var totalCost = 0.0

        for entry in entries {
            totalTokens = totalTokens + entry.tokenCount
            totalCost += entry.costUSD
        }

        return TokenUsageSummary(
            tokens: totalTokens,
            costUSD: totalCost,
            period: period
        )
    }

    /// Fetch usage breakdown by model for a period
    func fetchByModel(for period: UsagePeriod) throws -> [String: TokenCount] {
        let startDate = period.startDate
        let descriptor = FetchDescriptor<TokenLogEntry>(
            predicate: #Predicate { $0.timestamp >= startDate }
        )

        let entries = try modelContext.fetch(descriptor)

        var byModel: [String: TokenCount] = [:]
        for entry in entries {
            let existing = byModel[entry.modelName] ?? .zero
            byModel[entry.modelName] = existing + entry.tokenCount
        }

        return byModel
    }

    /// Fetch per-day token/cost points for the last `days` days (oldest → newest).
    func fetchDailyTokenPoints(days: Int = 30) throws -> [DailyTokenPoint] {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())
        let startDate = calendar.date(byAdding: .day, value: -(days - 1), to: todayStart) ?? todayStart
        let descriptor = FetchDescriptor<TokenLogEntry>(
            predicate: #Predicate { $0.timestamp >= startDate }
        )
        let entries = try modelContext.fetch(descriptor)

        var costByDay: [Date: Double] = [:]
        var tokensByDay: [Date: Int] = [:]
        for entry in entries {
            let day = calendar.startOfDay(for: entry.timestamp)
            costByDay[day, default: 0] += entry.costUSD
            tokensByDay[day, default: 0] += entry.tokenCount.totalTokens
        }

        return (0..<days).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            return DailyTokenPoint(date: day, costUSD: costByDay[day] ?? 0, tokens: tokensByDay[day] ?? 0)
        }
    }

    /// Fetch normalized Claude effort samples for session-level aggregation.
    func fetchEffortUsageSamples(since startDate: Date) throws -> [EffortUsageSample] {
        let descriptor = FetchDescriptor<TokenLogEntry>(
            predicate: #Predicate { $0.timestamp >= startDate }
        )
        return try modelContext.fetch(descriptor).compactMap { entry in
            guard let sessionID = entry.sessionID?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !sessionID.isEmpty
            else {
                return nil
            }
            return EffortUsageSample(
                provider: .claude,
                sessionID: sessionID,
                effortLevel: entry.effortLevel,
                timestamp: entry.timestamp,
                isSubagentSession: entry.isSubagentSession ?? false
            )
        }
    }

    /// Aggregate one calendar year for Wrapped, or `nil` when the year has no usage.
    ///
    /// Rows are folded in batches, so a year of entries is never materialized at once.
    func fetchWrappedSummary(year: Int) throws -> WrappedSummary? {
        let calendar = Calendar.current
        guard let start = calendar.date(from: DateComponents(year: year)),
              let end = calendar.date(from: DateComponents(year: year + 1))
        else {
            return nil
        }
        let descriptor = FetchDescriptor<TokenLogEntry>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end }
        )

        var builder = WrappedSummary.Builder(year: year, calendar: calendar)
        // What a cached token saved over a fresh input token, per model.
        var savingsPerCacheReadToken: [String: Double] = [:]
        try modelContext.enumerate(descriptor, batchSize: 5_000) { entry in
            let model = entry.modelName
            let savingsPerToken: Double
            if let cached = savingsPerCacheReadToken[model] {
                savingsPerToken = cached
            } else {
                let rates = ModelPricing.rates(for: model)
                savingsPerToken = rates.map { max(0, $0.inputPerMTok - $0.cacheReadPerMTok) / 1_000_000 } ?? 0
                savingsPerCacheReadToken[model] = savingsPerToken
            }
            builder.add(
                timestamp: entry.timestamp,
                modelName: model,
                totalTokens: entry.totalTokens,
                cacheReadTokens: entry.cacheReadTokens,
                costUSD: entry.costUSD,
                cacheSavingsUSD: Double(entry.cacheReadTokens) * savingsPerToken,
                isFastMode: entry.isFastMode
            )
        }
        return builder.build()
    }

    /// Fetch complete snapshot for display.
    ///
    /// The 30-day summary and its per-model breakdown are derived from a single fetch.
    /// They used to call `fetchSummary(for: .last30Days)` and `fetchByModel(for: .last30Days)`
    /// separately, which materialized the same ~28k-row window twice on every refresh.
    func fetchSnapshot() throws -> TokenUsageSnapshot {
        let today = try fetchSummary(for: .today)

        let startDate = UsagePeriod.last30Days.startDate
        let descriptor = FetchDescriptor<TokenLogEntry>(
            predicate: #Predicate { $0.timestamp >= startDate }
        )

        var totalTokens = TokenCount.zero
        var totalCost = 0.0
        var byModel: [String: TokenCount] = [:]
        var lastUsedAt: Date?
        for entry in try modelContext.fetch(descriptor) {
            let tokens = entry.tokenCount
            totalTokens = totalTokens + tokens
            totalCost += entry.costUSD
            byModel[entry.modelName] = (byModel[entry.modelName] ?? .zero) + tokens
            lastUsedAt = lastUsedAt.map { max($0, entry.timestamp) } ?? entry.timestamp
        }

        return TokenUsageSnapshot(
            today: today,
            last30Days: TokenUsageSummary(
                tokens: totalTokens,
                costUSD: totalCost,
                period: .last30Days
            ),
            byModel: byModel,
            fetchedAt: Date(),
            lastUsedAt: lastUsedAt
        )
    }
}

/// Background actor for importing token usage data.
///
/// A plain actor that owns its context, not a `@ModelActor`: `DefaultSerialModelExecutor`
/// runs its jobs on the main thread (measured on macOS 27.3, whichever thread created the
/// actor), so every import and query blocked the UI. A plain actor runs on the shared pool.
actor TokenUsageImporter {
    private let modelContainer: ModelContainer
    private lazy var modelContext = ModelContext(modelContainer)

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    /// Import usage entries idempotently and refresh metadata on existing composite IDs.
    func importEntries(_ entries: [(entry: UsageEntry, messageId: String, requestId: String)]) throws -> Int {
        guard !entries.isEmpty else { return 0 }

        let candidates = entries.map { item in
            (
                entry: item.entry,
                messageId: item.messageId,
                requestId: item.requestId,
                id: "\(item.messageId):\(item.requestId)"
            )
        }
        var existingEntries = try existingEntries(matching: candidates.map(\.id))
        var seenIDs = Set(existingEntries.keys)
        var insertedCount = 0
        var updatedMetadata = false

        for candidate in candidates {
            let entry = candidate.entry
            if let stored = existingEntries[candidate.id] {
                if stored.sessionID != entry.sessionID {
                    stored.sessionID = entry.sessionID
                    updatedMetadata = true
                }
                let effortLevelRaw = entry.effortLevel?.rawValue
                if stored.effortLevelRaw != effortLevelRaw {
                    stored.effortLevelRaw = effortLevelRaw
                    updatedMetadata = true
                }
                if stored.isSubagentSession != entry.isSubagentSession {
                    stored.isSubagentSession = entry.isSubagentSession
                    updatedMetadata = true
                }
                continue
            }

            guard seenIDs.insert(candidate.id).inserted else { continue }
            let cost = calculateCost(tokens: entry.tokens, model: entry.model, fastMode: entry.fastMode)

            let logEntry = TokenLogEntry(
                messageId: candidate.messageId,
                requestId: candidate.requestId,
                modelName: entry.model,
                inputTokens: entry.tokens.inputTokens,
                outputTokens: entry.tokens.outputTokens,
                cacheCreationTokens: entry.tokens.cacheCreationTokens,
                cacheReadTokens: entry.tokens.cacheReadTokens,
                timestamp: entry.timestamp,
                costUSD: cost,
                sessionID: entry.sessionID,
                effortLevelRaw: entry.effortLevel?.rawValue,
                isSubagentSession: entry.isSubagentSession,
                cacheCreation1hTokens: entry.tokens.cacheCreation1hTokens,
                isFastMode: entry.fastMode
            )

            modelContext.insert(logEntry)
            existingEntries[candidate.id] = logEntry
            insertedCount += 1
        }

        if insertedCount > 0 || updatedMetadata {
            try modelContext.save()
        }

        return insertedCount
    }

    private func existingEntries(matching ids: [String]) throws -> [String: TokenLogEntry] {
        let uniqueIDs = Array(Set(ids))
        guard !uniqueIDs.isEmpty else { return [:] }

        var result: [String: TokenLogEntry] = [:]
        for startIndex in stride(from: 0, to: uniqueIDs.count, by: 500) {
            let endIndex = min(startIndex + 500, uniqueIDs.count)
            let batch = Array(uniqueIDs[startIndex..<endIndex])
            let descriptor = FetchDescriptor<TokenLogEntry>(
                predicate: #Predicate { batch.contains($0.id) }
            )
            for entry in try modelContext.fetch(descriptor) {
                result[entry.id] = entry
            }
        }
        return result
    }

    /// Cost for a Claude log entry. Routes through the shared `ModelPricing.costUSD` so the persisted
    /// number matches the in-memory aggregation path (tiered cache + fast-mode aware).
    private func calculateCost(tokens: TokenCount, model: String, fastMode: Bool) -> Double {
        ModelPricing.costUSD(
            provider: "anthropic",
            model: model,
            inputTokens: tokens.inputTokens,
            outputTokens: tokens.outputTokens,
            cacheReadTokens: tokens.cacheReadTokens,
            cacheWriteTokens: tokens.cacheCreationTokens,
            reasoningTokens: tokens.reasoningTokens,
            cacheWrite1hTokens: tokens.cacheCreation1hTokens,
            fastMode: fastMode
        ) ?? 0
    }

    /// Recalculate costs for entries that were imported with $0 cost due to unrecognized models
    func recalculateZeroCostEntries() throws -> Int {
        let descriptor = FetchDescriptor<TokenLogEntry>(
            predicate: #Predicate { $0.costUSD == 0 }
        )

        let entries = try modelContext.fetch(descriptor)
        var updatedCount = 0

        for entry in entries {
            let cost = calculateCost(
                tokens: entry.tokenCount,
                model: entry.modelName,
                fastMode: entry.isFastMode
            )
            if cost > 0 {
                entry.costUSD = cost
                updatedCount += 1
            }
        }

        if updatedCount > 0 {
            try modelContext.save()
        }

        return updatedCount
    }

    /// Re-price every persisted entry with the current cost model. Used once after a cost-model
    /// upgrade. Rows imported before the 1h-cache / fast-mode fields existed re-price with those
    /// defaulting to 0 / standard, so they gain any model-rate corrections but not the new granularity.
    func recalculateAllCosts() throws -> Int {
        let entries = try modelContext.fetch(FetchDescriptor<TokenLogEntry>())
        var updatedCount = 0

        for entry in entries {
            let cost = calculateCost(
                tokens: entry.tokenCount,
                model: entry.modelName,
                fastMode: entry.isFastMode
            )
            if abs(cost - entry.costUSD) > 1e-9 {
                entry.costUSD = cost
                updatedCount += 1
            }
        }

        if updatedCount > 0 {
            try modelContext.save()
        }

        return updatedCount
    }

    /// Batch-delete entries (and stale file bookmarks) older than the 13-month
    /// retention window. Runs in-store without materializing rows — unlike the
    /// legacy fetch-then-loop that used to live on the main-actor facade.
    func cleanupOldEntries() throws {
        let cutoffDate = Calendar.current.date(byAdding: .month, value: -13, to: Date()) ?? Date()
        try modelContext.delete(
            model: TokenLogEntry.self,
            where: #Predicate { $0.timestamp < cutoffDate }
        )
        // Files untouched for the whole retention window are past the scan cutoff and
        // will never be read again, so their incremental-read bookmarks can go too.
        try modelContext.delete(
            model: ImportedFile.self,
            where: #Predicate { $0.lastModified < cutoffDate }
        )
        try modelContext.save()
    }

}

/// Repository for querying token usage data via SwiftData (main actor for UI)
@MainActor
final class TokenUsageRepository {
    private let modelContext: ModelContext
    private let importer: TokenUsageImporter
    private let querier: TokenUsageQuerier

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        self.importer = TokenUsageImporter(modelContainer: modelContext.container)
        self.querier = TokenUsageQuerier(modelContainer: modelContext.container)
    }

    // MARK: - Import Operations

    /// Import usage entries in background and update file state
    func importEntries(
        _ entries: [(entry: UsageEntry, messageId: String, requestId: String)],
        forFile fileURL: URL,
        newByteOffset: Int64,
        newFileSize: Int64,
        newModified: Date
    ) async throws {
        await LiteLLMPricingCache.shared.refreshIfNeeded()
        _ = try await importer.importEntries(entries)

        // Update file state on main actor
        try updateFileState(
            path: fileURL.path,
            byteOffset: newByteOffset,
            fileSize: newFileSize,
            lastModified: newModified
        )
    }

    /// Recalculate costs for entries that were imported with $0 cost (e.g., new model pricing added)
    func recalculateZeroCostEntries() async throws -> Int {
        await LiteLLMPricingCache.shared.refreshIfNeeded()
        return try await importer.recalculateZeroCostEntries()
    }

    /// Re-price all persisted entries with the current cost model (used once after a cost-model upgrade).
    func recalculateAllCosts() async throws -> Int {
        await LiteLLMPricingCache.shared.refreshIfNeeded()
        return try await importer.recalculateAllCosts()
    }

    // MARK: - File State Operations

    /// Get all file states as a dictionary for incremental reading
    func getAllFileStates() throws -> [String: TokenUsageService.FileState] {
        let descriptor = FetchDescriptor<ImportedFile>()
        let files = try modelContext.fetch(descriptor)

        var states: [String: TokenUsageService.FileState] = [:]
        for file in files {
            states[file.path] = TokenUsageService.FileState(
                byteOffset: file.lastProcessedByteOffset,
                fileSize: file.fileSize,
                lastModified: file.lastModified
            )
        }
        return states
    }

    /// Get or create ImportedFile record for a file
    func getFileState(for path: String) throws -> ImportedFile? {
        let descriptor = FetchDescriptor<ImportedFile>(
            predicate: #Predicate { $0.path == path }
        )
        return try modelContext.fetch(descriptor).first
    }

    /// Update file state after successful import
    func updateFileState(path: String, byteOffset: Int64, fileSize: Int64, lastModified: Date) throws {
        if let existing = try getFileState(for: path) {
            existing.lastProcessedByteOffset = byteOffset
            existing.fileSize = fileSize
            existing.lastModified = lastModified
        } else {
            let newState = ImportedFile(
                path: path,
                lastProcessedByteOffset: byteOffset,
                fileSize: fileSize,
                lastModified: lastModified
            )
            modelContext.insert(newState)
        }

        try modelContext.save()
    }

    /// Reset file state (e.g., when file was truncated)
    func resetFileState(for path: String) throws {
        if let existing = try getFileState(for: path) {
            existing.lastProcessedByteOffset = 0
            existing.fileSize = 0
            try modelContext.save()
        }
    }

    // MARK: - Query Operations (async, runs on background actor)

    /// Fetch aggregated summary for a period (non-blocking)
    func fetchSummary(for period: UsagePeriod) async throws -> TokenUsageSummary {
        try await querier.fetchSummary(for: period)
    }

    /// Fetch usage breakdown by model for a period (non-blocking)
    func fetchByModel(for period: UsagePeriod) async throws -> [String: TokenCount] {
        try await querier.fetchByModel(for: period)
    }

    /// Fetch complete snapshot for display (non-blocking)
    func fetchSnapshot() async throws -> TokenUsageSnapshot {
        try await querier.fetchSnapshot()
    }

    /// Fetch per-day token/cost points (non-blocking)
    func fetchDailyTokenPoints(days: Int = 30) async throws -> [DailyTokenPoint] {
        try await querier.fetchDailyTokenPoints(days: days)
    }

    func fetchEffortUsageSamples(since startDate: Date) async throws -> [EffortUsageSample] {
        try await querier.fetchEffortUsageSamples(since: startDate)
    }

    /// Get total entry count (for debugging/stats)
    func getEntryCount() throws -> Int {
        let descriptor = FetchDescriptor<TokenLogEntry>()
        return try modelContext.fetchCount(descriptor)
    }

    /// Clean up entries older than the retention period (13 months) on the background actor.
    /// 13 months ensures a full calendar year is available for the "Wrapped" feature.
    func cleanupOldEntries() async throws {
        try await importer.cleanupOldEntries()
    }

    /// Reset only incremental cursors in the same context used to read them.
    /// Token rows stay available and the importer updates their metadata in place.
    func resetImportedFileStatesForMetadataBackfill() throws {
        for file in try modelContext.fetch(FetchDescriptor<ImportedFile>()) {
            modelContext.delete(file)
        }
        try modelContext.save()
    }
}
#endif
