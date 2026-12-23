//
//  DependencyContainer.swift
//  AgentUsage
//
//  Centralized dependency injection container for services
//

import Foundation
import AgentUsageKit
#if os(macOS)
import SwiftData
#endif

/// Centralized container for creating and managing dependencies
/// Provides platform-specific service initialization
enum DependencyContainer {
    // MARK: - Credential Services

    #if os(macOS)
    /// Create the Mac-only credential provider
    static func createCredentialProvider() -> any CredentialProvider {
        return MacOSCredentialService()
    }

    // MARK: - API Services

    /// Create the Claude API service
    static func createAPIService() -> ClaudeAPIService {
        ClaudeAPIService()
    }

    #endif

    // MARK: - Token Usage Services (macOS only)

    #if os(macOS)
    /// Create the token usage service for local JSONL log parsing.
    ///
    /// Codex sources are attached unconditionally: each no-ops when its data path
    /// is absent or the user has not yet granted sandbox access, so there is no
    /// launch-time `fileExists` probe.
    static func createTokenUsageService(defaults: UserDefaults = .standard) -> TokenUsageService {
        let sources: [any UsageLogSource] = [
            CodexLogSource(),
            // GrokLogSource(), // Disabled: Grok Build 2.0.15 no longer writes the updates.jsonl logs this reads.
            // OpenCodeLogSource(), // Disabled: OpenCode usage is currently unreliable.
        ]
        // Providers turned off in Settings are skipped at read time, so a toggle
        // takes effect on the next refresh without rebuilding the service.
        return TokenUsageService(
            extraSources: sources,
            isProviderEnabled: ProviderSettings.enabledCheck(defaults: defaults)
        )
    }

    /// Create the macOS token import/query coordinator at the composition root.
    static func createTokenUsageCoordinator(
        modelContext: ModelContext,
        defaults: UserDefaults = .standard
    ) -> TokenUsageCoordinator {
        TokenUsageCoordinator(
            tokenService: createTokenUsageService(defaults: defaults),
            modelContext: modelContext
        )
    }

    /// Create usage-history persistence backed by the app's SwiftData container.
    static func createUsageHistoryService(modelContext: ModelContext) -> UsageHistoryService {
        UsageHistoryService(
            repository: UsageHistoryRepository(modelContainer: modelContext.container)
        )
    }

    /// Create rate-window services for optional macOS providers.
    ///
    /// Attached unconditionally for the same reason as `createTokenUsageService`: each
    /// service no-ops without local credentials/data or sandbox access, and the
    /// `UsageViewModel` decides what to surface from whether data actually comes back.
    static func createProviderUsageServices(defaults: UserDefaults = .standard) -> [Provider: any ProviderUsageServiceProtocol] {
        [
            .codex: CodexUsageService(),
            // .grok: GrokUsageService(), // Disabled: Grok Build 2.0.15 signs in through Cursor, and the billing API rejects that token.
            // .antigravity: GoogleUsageService(), // Disabled: Cloud Code returns Antigravity quota only to requests that identify as Antigravity's own client.
            // .openCodeGo: OpenCodeGoLocalUsageService(), // Disabled: OpenCode usage is currently unreliable.
        ]
    }
    #endif

    // MARK: - ViewModel Factory

    #if os(macOS)
    /// Create the usage view model with all dependencies (macOS)
    /// - Parameter modelContext: SwiftData model context for token usage persistence
    /// - Returns: Configured UsageViewModel
    static func createUsageViewModel(modelContext: ModelContext) -> UsageViewModel {
        let credentialProvider = createCredentialProvider()
        let tokenUsageCoordinator = createTokenUsageCoordinator(modelContext: modelContext)
        let usageHistoryService = createUsageHistoryService(modelContext: modelContext)
        let providerUsageServices = createProviderUsageServices()
        return UsageViewModel(
            credentialProvider: credentialProvider,
            claudeLoginRenewal: .shared,
            tokenUsageCoordinator: tokenUsageCoordinator,
            providerUsageServices: providerUsageServices,
            usageHistoryService: usageHistoryService,
            usageSyncService: UsageSyncService.shared
        )
    }
    #else
    /// Create the usage view model with all dependencies (iOS)
    /// - Returns: Configured UsageViewModel
    static func createUsageViewModel() -> UsageViewModel {
        return UsageViewModel(
            usageSyncService: UsageSyncService.shared
        )
    }
    #endif
}
