//
//  TokenUsageServiceAggregationTests.swift
//  AgentUsageTests
//

#if os(macOS)
import Foundation
import Testing
@testable import AgentUsage
import AgentUsageKit

@Suite("TokenUsageService extra-provider aggregation", .serialized)
struct TokenUsageServiceAggregationTests {
    /// The same Codex session can reach the service twice, e.g. from `sessions` and
    /// `archived_sessions`, or from two sources. It must be counted once, and each
    /// provider's cost must come from its own fallback rates.
    @Test func dedupesAcrossSourcesAndPricesEachProviderWithFallbackRates() async throws {
        // Fallback pricing only: no LiteLLM map may be cached.
        LiteLLMPricingCache.shared.clearForTesting()
        defer { LiteLLMPricingCache.shared.clearForTesting() }

        let now = Date()
        let codexTokens = TokenCount(
            inputTokens: 1_000_000,
            outputTokens: 100_000,
            cacheCreationTokens: 0,
            cacheReadTokens: 200_000
        )
        let codexEntry = ProviderUsageEntry(
            provider: .codex,
            model: "gpt-5.5",
            pricingProviderKey: "openai",
            tokens: codexTokens,
            timestamp: now,
            dedupKey: "codex:session-1"
        )
        let grokEntry = ProviderUsageEntry(
            provider: .grok,
            model: "grok-4.6",
            pricingProviderKey: "xai",
            tokens: TokenCount(
                inputTokens: 500_000,
                outputTokens: 50_000,
                cacheCreationTokens: 100_000,
                cacheReadTokens: 1_000_000
            ),
            timestamp: now,
            dedupKey: "grok:session-1"
        )
        let service = TokenUsageService(extraSources: [
            StaticUsageLogSource(provider: .codex, entries: [codexEntry]),
            // A second source replays the same Codex session under the same key.
            StaticUsageLogSource(provider: .codex, entries: [codexEntry]),
            StaticUsageLogSource(provider: .grok, entries: [grokEntry]),
        ])

        let details = await service.fetchExtraProviderDetails(since: .distantPast)

        let codex = try #require(details[.codex])
        let grok = try #require(details[.grok])

        // gpt-5.5 fallback: $5 input, $30 output, $0.50 cache read per MTok.
        let gpt55 = ModelPricing.gpt55
        let expectedCodexCost = (1_000_000 * gpt55.inputPerMTok
            + 100_000 * gpt55.outputPerMTok
            + 200_000 * gpt55.cacheReadPerMTok) / 1_000_000
        #expect(abs(expectedCodexCost - 8.10) < 1e-9)
        #expect(codex.last30Days.tokens.totalTokens == 1_300_000)
        #expect(codex.last30Days.tokens.inputTokens == 1_000_000)
        #expect(abs(codex.last30Days.costUSD - expectedCodexCost) < 1e-9)
        #expect(abs(codex.today.costUSD - expectedCodexCost) < 1e-9)
        #expect(codex.byModel["gpt-5.5"]?.totalTokens == 1_300_000)

        // grok-4.6 fallback: $2 input, $6 output, $2 cache write, $0.50 cache read per MTok.
        let grok46 = ModelPricing.grok46
        let expectedGrokCost = (500_000 * grok46.inputPerMTok
            + 50_000 * grok46.outputPerMTok
            + 100_000 * grok46.cacheWritePerMTok
            + 1_000_000 * grok46.cacheReadPerMTok) / 1_000_000
        #expect(abs(expectedGrokCost - 2.00) < 1e-9)
        #expect(grok.last30Days.tokens.totalTokens == 1_650_000)
        #expect(abs(grok.last30Days.costUSD - expectedGrokCost) < 1e-9)

        let samples = await service.fetchExtraProviderEffortSamples(since: .distantPast)
        #expect(samples.filter { $0.provider == .codex }.count == 1)
        #expect(samples.filter { $0.provider == .grok }.count == 1)
    }

    @Test func disabledProviderSourceIsNeverRead() async {
        let now = Date()
        let codexSource = StaticUsageLogSource(provider: .codex, entries: [
            ProviderUsageEntry(
                provider: .codex,
                model: "gpt-5.5",
                tokens: TokenCount(inputTokens: 10, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0),
                timestamp: now,
                dedupKey: "codex:session-1"
            ),
        ])
        let grokSource = StaticUsageLogSource(provider: .grok, entries: [
            ProviderUsageEntry(
                provider: .grok,
                model: "grok-4.6",
                tokens: TokenCount(inputTokens: 10, outputTokens: 5, cacheCreationTokens: 0, cacheReadTokens: 0),
                timestamp: now,
                dedupKey: "grok:session-1"
            ),
        ])
        let service = TokenUsageService(
            extraSources: [codexSource, grokSource],
            isProviderEnabled: { $0 != .grok }
        )

        let details = await service.fetchExtraProviderDetails(since: .distantPast)
        let samples = await service.fetchExtraProviderEffortSamples(since: .distantPast)

        #expect(details[.codex]?.last30Days.tokens.totalTokens == 15)
        #expect(details[.grok] == nil)
        #expect(samples.allSatisfy { $0.provider == .codex })
        #expect(await grokSource.fetchCount == 0)
    }

    @Test func disabledClaudeLeavesClaudeLogsUnread() async throws {
        let service = TokenUsageService(isProviderEnabled: { $0 != .claude })

        let parsed = try await service.fetchParsedEntries(fileStates: [:])

        #expect(parsed.isEmpty)
    }

    /// After an import, appending one complete record must surface it on the next
    /// incremental pass instead of being skipped as a "partial first line".
    @Test @MainActor func incrementalImportParsesFirstAppendedRecord() async throws {
        let url = try Self.makeTemporaryJSONL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try Self.append(Self.claudeLine(id: "1") + "\n", to: url)
        let service = TokenUsageService(readChunkSize: 37)

        let first = try await service.parseJSONLFileIncremental(at: url, fromState: .initial)
        #expect(first.entries.map { $0.messageId } == ["msg-1"])

        try Self.append(Self.claudeLine(id: "2") + "\n", to: url)
        let second = try await service.parseJSONLFileIncremental(at: url, fromState: Self.state(from: first))

        #expect(second.entries.map { $0.messageId } == ["msg-2"])
        #expect(try second.newByteOffset == Self.fileSize(of: url))
    }

    /// A record still being written is left unread, then parsed exactly once when complete.
    @Test @MainActor func trailingPartialLineIsParsedOnceAfterCompletion() async throws {
        let url = try Self.makeTemporaryJSONL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let firstLine = Self.claudeLine(id: "1") + "\n"
        let secondLine = Self.claudeLine(id: "2")
        let splitIndex = secondLine.index(secondLine.startIndex, offsetBy: 40)
        try Self.append(firstLine + String(secondLine[..<splitIndex]), to: url)
        let service = TokenUsageService(readChunkSize: 29)

        let first = try await service.parseJSONLFileIncremental(at: url, fromState: .initial)
        #expect(first.entries.map { $0.messageId } == ["msg-1"])
        #expect(first.newByteOffset == Int64(firstLine.utf8.count))

        try Self.append(String(secondLine[splitIndex...]) + "\n", to: url)
        let second = try await service.parseJSONLFileIncremental(at: url, fromState: Self.state(from: first))
        #expect(second.entries.map { $0.messageId } == ["msg-2"])
        #expect(try second.newByteOffset == Self.fileSize(of: url))

        let third = try await service.parseJSONLFileIncremental(at: url, fromState: Self.state(from: second))
        #expect(third.entries.isEmpty)
    }

    private static func claudeLine(id: String) -> String {
        #"{"type":"assistant","timestamp":"2026-07-12T00:00:00.000Z","requestId":"req-\#(id)","message":{"id":"msg-\#(id)","model":"claude-opus-4-6","usage":{"input_tokens":10,"output_tokens":2}}}"#
    }

    private static func makeTemporaryJSONL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("session.jsonl")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return url
    }

    private static func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    private static func fileSize(of url: URL) throws -> Int64 {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64)
    }

    private static func state(from result: TokenUsageService.IncrementalParseResult) -> TokenUsageService.FileState {
        TokenUsageService.FileState(
            byteOffset: result.newByteOffset,
            fileSize: result.newFileSize,
            lastModified: result.newModified
        )
    }
    /// Wrapped totals Codex and Grok alongside Claude: each logged request counts once,
    /// and a provider turned off in Settings is left out.
    @Test func addsEnabledExtraProvidersToWrapped() async throws {
        LiteLLMPricingCache.shared.clearForTesting()
        defer { LiteLLMPricingCache.shared.clearForTesting() }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let march = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 12)))
        let lastYear = try #require(calendar.date(from: DateComponents(year: 2025, month: 12, day: 31, hour: 12)))
        func entry(_ provider: Provider, _ model: String, _ key: String, at date: Date) -> ProviderUsageEntry {
            ProviderUsageEntry(
                provider: provider,
                model: model,
                tokens: TokenCount(inputTokens: 1_000, outputTokens: 100, cacheCreationTokens: 0, cacheReadTokens: 0),
                timestamp: date,
                dedupKey: key
            )
        }
        let codex = entry(.codex, "gpt-5.5", "codex:1", at: march)
        let service = TokenUsageService(
            extraSources: [
                StaticUsageLogSource(provider: .codex, entries: [codex, entry(.codex, "gpt-5.5", "codex:old", at: lastYear)]),
                StaticUsageLogSource(provider: .codex, entries: [codex]),
                StaticUsageLogSource(provider: .grok, entries: [entry(.grok, "grok-4.6", "grok:1", at: march)]),
            ],
            isProviderEnabled: { $0 != .grok }
        )

        let builder = await service.addExtraProviderUsage(to: WrappedSummary.Builder(year: 2026, calendar: calendar))
        let summary = try #require(builder.build())

        #expect(summary.totalTokens == 1_100)
        #expect(summary.modelShares.map(\.modelName) == ["GPT 5.5"])
        #expect(summary.monthlyTokens[2].tokens == 1_100)
        #expect(summary.totalCostUSD > 0)
    }
}
#endif
