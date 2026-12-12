//
//  TokenUsageSchemaTests.swift
//  AgentUsageTests
//

import Foundation
import SwiftData
import Testing
@testable import AgentUsage

@Suite("TokenUsageSchema")
struct TokenUsageSchemaTests {
    /// The on-disk table names come from these entity names, so the frozen nested types must keep
    /// the unqualified names the store was created with.
    @Test func latestSchemaKeepsStoreEntityNames() {
        let schema = Schema(versionedSchema: TokenUsageSchemaV3.self)

        #expect(Set(schema.entities.map(\.name)) == [
            "TokenLogEntry",
            "ImportedFile",
            "DailyUsageRecordEntity",
            "ProviderWindowDailyPeakEntity",
            "TokenDailyRollup",
            "EffortSessionRollup",
            "TokenRollupState",
        ])
    }

    @Test func migrationPlanEndsAtTheContainerSchema() throws {
        let latest = try #require(TokenUsageMigrationPlan.schemas.last)

        #expect(ObjectIdentifier(latest) == ObjectIdentifier(TokenUsageSchemaV3.self))
    }

    @Test func containerFromMigrationPlanInsertsAndFetchesEntries() throws {
        let schema = Schema(versionedSchema: TokenUsageSchemaV3.self)
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: schema,
            migrationPlan: TokenUsageMigrationPlan.self,
            configurations: [configuration]
        )
        let context = ModelContext(container)
        let timestamp = Date(timeIntervalSince1970: 1_800_000_000)

        context.insert(TokenLogEntry(
            messageId: "msg",
            requestId: "req",
            modelName: "claude-opus-4-5",
            inputTokens: 10,
            outputTokens: 20,
            cacheCreationTokens: 30,
            cacheReadTokens: 40,
            timestamp: timestamp,
            costUSD: 1.25,
            sessionID: "session",
            cacheCreation1hTokens: 5,
            isFastMode: true
        ))
        context.insert(ImportedFile(path: "/tmp/log.jsonl", lastProcessedByteOffset: 128, fileSize: 256))
        try context.save()

        let entries = try context.fetch(FetchDescriptor<TokenLogEntry>(
            predicate: #Predicate { $0.timestamp >= timestamp }
        ))
        let entry = try #require(entries.first)
        #expect(entries.count == 1)
        #expect(entry.id == "msg:req")
        #expect(entry.totalTokens == 100)
        #expect(entry.cacheCreation1hTokens == 5)
        #expect(entry.isFastMode)
        #expect(entry.sessionID == "session")

        let files = try context.fetch(FetchDescriptor<ImportedFile>())
        #expect(files.map(\.path) == ["/tmp/log.jsonl"])
        #expect(files.first?.needsImport(currentSize: 512, currentModified: .distantPast) == .incrementalImport)
    }
}
