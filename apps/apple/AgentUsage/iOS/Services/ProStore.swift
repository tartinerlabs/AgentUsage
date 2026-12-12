//
//  ProStore.swift
//  AgentUsage
//
//  The Agent Usage Pro entitlement: a one-time, non-consumable purchase sold
//  only on iPhone and iPad. Pro unlocks the widgets, Live Activity pinning and
//  Pin at Limit; everything else stays free.
//

#if os(iOS)
import AgentUsageKit
import Observation
import OSLog
import StoreKit
import WidgetKit
import SwiftUI

/// Opens the paywall in the current window. Each scene owns its sheet, so
/// iPad windows don't open or close each other's paywall.
struct PresentProPaywallAction {
    var action: (PaywallSource) -> Void = { _ in }

    func callAsFunction(_ source: PaywallSource) { action(source) }
}

/// Where the paywall was opened from, sent with `paywall_viewed`.
enum PaywallSource: String {
    case settings
    case pinAtLimit = "pin_at_limit"
    case pinMenu = "pin_menu"
    case usageSource = "usage_source"
    case lockedWidget = "locked_widget"
}

extension EnvironmentValues {
    @Entry var presentProPaywall = PresentProPaywallAction()
}

@Observable
final class ProStore {
    static let productID = "com.tartinerlabs.AgentUsage.pro.lifetime"

    /// Starts from the App Group mirror so a relaunch is never briefly locked,
    /// then follows StoreKit.
    private(set) var isUnlocked: Bool
    private(set) var isRestoring = false

    /// Called after the entitlement changes, so Live Activities can end on a
    /// refund and auto-pin can resume after a purchase.
    @ObservationIgnored var onChange: ((Bool) async -> Void)?

    @ObservationIgnored private let storage: WidgetDataStorage
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init(storage: WidgetDataStorage = .shared) {
        self.storage = storage
        isUnlocked = storage.isProUnlocked
    }

    /// Listens for purchases, including those made from StoreKit views, on
    /// other devices, by Ask to Buy and by Family Sharing, and for refunds.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    // A new purchase, not one Restore Purchases re-delivers.
                    if transaction.productID == Self.productID,
                       transaction.ownershipType == .purchased,
                       transaction.revocationDate == nil,
                       transaction.purchaseDate.timeIntervalSinceNow > -300 {
                        Analytics.capture(.proPurchased)
                    }
                    await transaction.finish()
                }
                await self?.refreshEntitlement()
            }
        }
        Task { await refreshEntitlement() }
    }

    /// Reads the current entitlement from StoreKit's on-device cache. Never
    /// asks for an Apple Account sign-in; that is what Restore Purchases is for.
    func refreshEntitlement() async {
        var entitled = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.productID == Self.productID,
                  transaction.revocationDate == nil else { continue }
            entitled = true
        }
        await apply(entitled)
    }

    /// Restore Purchases. Returns a message to show when nothing was restored.
    func restore() async -> String? {
        isRestoring = true
        defer { isRestoring = false }
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return nil
        } catch {
            Logger.pro.error("Restore failed: \(error.localizedDescription, privacy: .public)")
            return "Couldn't reach the App Store. Check your connection and try again."
        }
        await refreshEntitlement()
        Analytics.capture(.purchaseRestored, ["found": isUnlocked])
        return isUnlocked ? nil : "No Agent Usage Pro purchase was found for this Apple Account."
    }

    func apply(_ unlocked: Bool) async {
        // The mirror is rewritten even when unchanged, in case it was lost.
        if storage.isProUnlocked != unlocked {
            storage.setProUnlocked(unlocked)
            WidgetCenter.shared.reloadAllTimelines()
        }
        guard unlocked != isUnlocked else { return }
        isUnlocked = unlocked
        Logger.pro.info("Agent Usage Pro \(unlocked ? "unlocked" : "locked", privacy: .public)")
        await onChange?(unlocked)
    }
}
#endif
