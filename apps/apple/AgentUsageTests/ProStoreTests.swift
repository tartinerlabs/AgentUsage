//
//  ProStoreTests.swift
//  AgentUsageTests
//

#if os(iOS)
import AgentUsageKit
import Foundation
import StoreKitTest
import Testing
@testable import AgentUsage

@Suite("ProStore", .serialized)
@MainActor
struct ProStoreTests {
    @Test func purchaseUnlocksAndRefundLocksAgain() async throws {
        let session = try SKTestSession(configurationFileNamed: "AgentUsagePro")
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }

        let suiteName = "AgentUsageTests.widget.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let storage = WidgetDataStorage(suiteName: suiteName)
        let store = ProStore(storage: storage)
        var changes: [Bool] = []
        store.onChange = { changes.append($0) }

        await store.refreshEntitlement()
        #expect(!store.isUnlocked)
        #expect(!storage.isProUnlocked)

        let transaction = try await session.buyProduct(identifier: ProStore.productID)
        await store.refreshEntitlement()
        #expect(store.isUnlocked)
        #expect(storage.isProUnlocked)

        try session.refundTransaction(identifier: UInt(transaction.id))
        // The test session applies a refund asynchronously.
        for _ in 0..<20 where store.isUnlocked {
            try await Task.sleep(for: .milliseconds(100))
            await store.refreshEntitlement()
        }
        #expect(!store.isUnlocked)
        #expect(!storage.isProUnlocked)
        #expect(changes == [true, false])
    }

    @Test func startsFromTheAppGroupMirror() {
        let suiteName = "AgentUsageTests.widget.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let storage = WidgetDataStorage(suiteName: suiteName)
        storage.setProUnlocked(true)

        #expect(ProStore(storage: storage).isUnlocked)
    }
}
#endif
