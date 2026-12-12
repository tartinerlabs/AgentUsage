//
//  TokenUsageServiceProtocol.swift
//  AgentUsage
//

#if os(macOS)
import Foundation
import AgentUsageKit

/// Protocol for fetching local token usage from JSONL logs
/// Enables dependency injection and testing with mock implementations
protocol TokenUsageServiceProtocol: Actor {
    /// Fetch aggregated token usage from local JSONL logs
    /// - Returns: Token usage snapshot with today, 30-day, and by-model breakdowns
    /// - Throws: TokenUsageError on failure
    func fetchUsage() async throws -> TokenUsageSnapshot

    /// Fetch parsed entries grouped by file for SwiftData import (incremental)
    /// - Parameter fileStates: Current file states for incremental reading
    /// - Returns: Dictionary of file URLs to incremental parse results
    /// - Throws: TokenUsageError on failure
    func fetchParsedEntries(
        fileStates: [String: TokenUsageService.FileState]
    ) async throws -> [URL: TokenUsageService.IncrementalParseResult]

    /// Fetch full detail for non-Claude providers discovered from local sources.
    func fetchExtraProviderDetails(since: Date) async -> [Provider: ProviderDetail]

    /// Fetch session metadata for effort aggregation from non-Claude local sources.
    func fetchExtraProviderEffortSamples(since: Date) async -> [EffortUsageSample]

    /// Add the builder's year of usage from non-Claude local sources to a Wrapped builder.
    func addExtraProviderUsage(to builder: WrappedSummary.Builder) async -> WrappedSummary.Builder
}

extension TokenUsageServiceProtocol {
    func fetchExtraProviderEffortSamples(since _: Date) async -> [EffortUsageSample] { [] }
    func addExtraProviderUsage(to builder: WrappedSummary.Builder) async -> WrappedSummary.Builder { builder }
}
#endif
