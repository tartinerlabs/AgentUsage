//
//  MockNotificationService.swift
//  AgentUsageTests
//
//  Mock implementation of NotificationServiceProtocol for testing
//

import Foundation
@testable import AgentUsage
import AgentUsageKit

/// Mock notification service for testing
actor MockNotificationService: NotificationServiceProtocol {
    /// Configurable permission state
    var hasPermission = true
    var currentPermissionState: NotificationPermissionState = .authorized
    /// The state once the prompt has been answered, when it differs.
    private var stateAfterRequest: NotificationPermissionState?

    /// Track notification requests
    private(set) var permissionRequestCount = 0
    private(set) var permissionCheckCount = 0
    private(set) var thresholdCheckCount = 0

    /// Track threshold crossing calls
    private(set) var lastOldSnapshot: ProviderUsageSnapshot?
    private(set) var lastNewSnapshot: ProviderUsageSnapshot?
    private(set) var resetArmCount = 0
    private(set) var resetCancelCount = 0
    private(set) var lastResetSnapshots: [ProviderUsageSnapshot] = []

    func requestPermission() async -> Bool {
        permissionRequestCount += 1
        if let stateAfterRequest { currentPermissionState = stateAfterRequest }
        return hasPermission
    }

    func checkPermission() async -> Bool {
        permissionCheckCount += 1
        return hasPermission
    }

    func permissionState() async -> NotificationPermissionState {
        currentPermissionState
    }

    func checkThresholdCrossings(
        oldSnapshot: ProviderUsageSnapshot?,
        newSnapshot: ProviderUsageSnapshot
    ) async {
        thresholdCheckCount += 1
        lastOldSnapshot = oldSnapshot
        lastNewSnapshot = newSnapshot
    }

    func armResetNotifications(
        from snapshots: [ProviderUsageSnapshot],
        now: Date
    ) async {
        resetArmCount += 1
        lastResetSnapshots = snapshots
    }

    func cancelResetNotifications() async {
        resetCancelCount += 1
    }

    func configurePermission(
        state: NotificationPermissionState,
        grantsPermission: Bool,
        stateAfterRequest: NotificationPermissionState? = nil
    ) {
        currentPermissionState = state
        hasPermission = grantsPermission
        self.stateAfterRequest = stateAfterRequest
    }

    /// Reset mock state
    func reset() {
        hasPermission = true
        currentPermissionState = .authorized
        stateAfterRequest = nil
        permissionRequestCount = 0
        permissionCheckCount = 0
        thresholdCheckCount = 0
        resetArmCount = 0
        resetCancelCount = 0
        lastOldSnapshot = nil
        lastNewSnapshot = nil
        lastResetSnapshots = []
    }
}
