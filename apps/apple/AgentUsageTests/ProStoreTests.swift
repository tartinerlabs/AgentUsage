//
//  ProStoreTests.swift
//  AgentUsageTests
//

#if os(iOS)
import AgentUsageKit
import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import AgentUsage

@Suite("ProStore", .serialized)
@MainActor
struct ProStoreTests {
    @Test func paywallCompletionUnlocksWithoutRestoreOrRefresh() async throws {
        let session = try SKTestSession(configurationFileNamed: "AgentUsagePro")
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }

        let suite = "AgentUsageTests.widget.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let storage = WidgetDataStorage(suiteName: suite)
        let store = ProStore(storage: storage)
        var changes: [Bool] = []
        store.onChange = { changes.append($0) }

        _ = await store.completePurchase(.success(.userCancelled))
        _ = await store.completePurchase(.success(.pending))
        #expect(!store.isUnlocked)
        let products = try await Product.products(for: [ProStore.productID])
        let product = try #require(products.first)
        let result = try await product.purchase()
        let message = await store.completePurchase(.success(result))
        #expect(message == nil)
        #expect(store.isUnlocked)
        #expect(storage.isProUnlocked)
        #expect(changes == [true])
    }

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
        try await waitForEntitlement(true, in: store)
        #expect(store.isUnlocked)
        #expect(storage.isProUnlocked)

        try session.refundTransaction(identifier: UInt(transaction.id))
        try await waitForEntitlement(false, in: store)
        #expect(!store.isUnlocked)
        #expect(!storage.isProUnlocked)
        #expect(changes == [true, false])
    }

    /// The test session applies purchases and refunds asynchronously, and
    /// slower on Xcode Cloud than locally.
    private func waitForEntitlement(_ expected: Bool, in store: ProStore) async throws {
        for _ in 0..<100 {
            await store.refreshEntitlement()
            if store.isUnlocked == expected { return }
            try await Task.sleep(for: .milliseconds(100))
        }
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
