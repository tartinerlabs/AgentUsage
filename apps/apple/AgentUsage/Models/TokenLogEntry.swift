//
//  TokenLogEntry.swift
//  AgentUsage
//

import Foundation
import AgentUsageKit
import SwiftData

/// The live model is the latest frozen schema's type. To change a stored property, add a
/// `TokenUsageSchemaV3` with its own copy, point this alias at it and add a migration stage;
/// editing the V2 type in place changes V2's hashes and existing stores stop opening.
typealias TokenLogEntry = TokenUsageSchemaV2.TokenLogEntry

extension TokenUsageSchemaV2 {
    /// Persisted token usage entry from Claude Code JSONL logs
    @Model
    final class TokenLogEntry {

        /// Every aggregation query filters on `timestamp >= startDate`. Without this index those fetches
        /// full-scan the table (`SCAN ZTOKENLOGENTRY`); at ~77k rows SQLite's sorter spilled to disk
        /// and the app exceeded macOS's 2 GB/24h disk-writes limit (reported, not killed).
        #Index<TokenLogEntry>([\.timestamp])

        /// Unique identifier: messageId:requestId composite
        @Attribute(.unique) var id: String

        /// Original message ID from the log
        var messageId: String

        /// Original request ID from the log
        var requestId: String

        /// Model name (e.g., "claude-opus-4-5-20250514")
        var modelName: String

        /// Claude session identifier. Nil or empty for legacy rows imported before
        /// session metadata was captured. This stays optional so rows written by an
        /// older app binary after a lightweight migration remain materializable.
        var sessionID: String? = nil

        /// Normalized effort-level value. Optional for logs and migrated rows that do not expose it.
        var effortLevelRaw: String? = nil

        /// True for entries imported from Claude subagent session files. Nil is the
        /// migration-safe legacy representation and is treated as false by readers.
        var isSubagentSession: Bool? = nil

        /// Token counts
        var inputTokens: Int
        var outputTokens: Int
        var cacheCreationTokens: Int
        var cacheReadTokens: Int
        /// Subset of `cacheCreationTokens` written with a 1-hour TTL (billed at 2× input). Default 0 for
        /// rows imported before this field existed (lightweight SwiftData migration).
        var cacheCreation1hTokens: Int = 0

        /// Timestamp from the log entry. The `hashModifier` changes the entity's version hash so
        /// `TokenUsageMigrationPlan` actually migrates existing stores and adds the index above —
        /// an index alone leaves the hash unchanged. Don't remove or rename it.
        @Attribute(hashModifier: "timestamp-indexed") var timestamp: Date

        /// Cost in USD calculated at import time
        var costUSD: Double

        /// Whether the request was served in fast mode (premium pricing). Default false for migrated rows.
        var isFastMode: Bool = false

        init(
            messageId: String,
            requestId: String,
            modelName: String,
            inputTokens: Int,
            outputTokens: Int,
            cacheCreationTokens: Int,
            cacheReadTokens: Int,
            timestamp: Date,
            costUSD: Double,
            sessionID: String? = nil,
            effortLevelRaw: String? = nil,
            isSubagentSession: Bool? = nil,
            cacheCreation1hTokens: Int = 0,
            isFastMode: Bool = false
        ) {
            self.id = "\(messageId):\(requestId)"
            self.messageId = messageId
            self.requestId = requestId
            self.modelName = modelName
            self.sessionID = sessionID
            self.effortLevelRaw = effortLevelRaw
            self.isSubagentSession = isSubagentSession
            self.inputTokens = inputTokens
            self.outputTokens = outputTokens
            self.cacheCreationTokens = cacheCreationTokens
            self.cacheReadTokens = cacheReadTokens
            self.cacheCreation1hTokens = cacheCreation1hTokens
            self.timestamp = timestamp
            self.costUSD = costUSD
            self.isFastMode = isFastMode
        }

        var effortLevel: EffortLevel? {
            effortLevelRaw.map(EffortLevel.init(rawValue:))
        }

        /// Total tokens for this entry
        var totalTokens: Int {
            inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens
        }

        /// Convert to TokenCount for aggregation
        var tokenCount: TokenCount {
            TokenCount(
                inputTokens: inputTokens,
                outputTokens: outputTokens,
                cacheCreationTokens: cacheCreationTokens,
                cacheReadTokens: cacheReadTokens,
                cacheCreation1hTokens: cacheCreation1hTokens
            )
        }
    }
}

// MARK: - Schema versions

/// Store schema before `TokenLogEntry` gained its timestamp index. Kept only so the
/// migration plan can recognise existing stores; do not use these types directly.
nonisolated enum TokenUsageSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            TokenLogEntry.self,
            TokenUsageSchemaV2.ImportedFile.self,
            TokenUsageSchemaV2.DailyUsageRecordEntity.self,
            TokenUsageSchemaV2.ProviderWindowDailyPeakEntity.self,
        ]
    }

    @Model
    final class TokenLogEntry {
        @Attribute(.unique) var id: String
        var messageId: String
        var requestId: String
        var modelName: String
        var sessionID: String? = nil
        var effortLevelRaw: String? = nil
        var isSubagentSession: Bool? = nil
        var inputTokens: Int
        var outputTokens: Int
        var cacheCreationTokens: Int
        var cacheReadTokens: Int
        var cacheCreation1hTokens: Int = 0
        var timestamp: Date
        var costUSD: Double
        var isFastMode: Bool = false

        init(
            messageId: String,
            requestId: String,
            modelName: String,
            inputTokens: Int,
            outputTokens: Int,
            cacheCreationTokens: Int,
            cacheReadTokens: Int,
            timestamp: Date,
            costUSD: Double
        ) {
            self.id = "\(messageId):\(requestId)"
            self.messageId = messageId
            self.requestId = requestId
            self.modelName = modelName
            self.inputTokens = inputTokens
            self.outputTokens = outputTokens
            self.cacheCreationTokens = cacheCreationTokens
            self.cacheReadTokens = cacheReadTokens
            self.timestamp = timestamp
            self.costUSD = costUSD
        }
    }
}

/// Store schema with `TokenLogEntry`'s `#Index` on `timestamp`. Frozen: its models are
/// nested types (declared in `extension TokenUsageSchemaV2` next to each model's helpers) and
/// the app uses them through top-level typealiases. Never change their stored properties or
/// attributes; add a V3 instead.
nonisolated enum TokenUsageSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [TokenLogEntry.self, ImportedFile.self, DailyUsageRecordEntity.self, ProviderWindowDailyPeakEntity.self]
    }
}

/// Current store schema: V2's four models, unchanged, plus the rollups that refresh-time reads use
/// in place of `TokenLogEntry` scans. The V2 types are reused rather than copied because none of
/// their stored properties change. Frozen like V2: never change these models' stored properties
/// or attributes; add a V4 instead.
nonisolated enum TokenUsageSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            TokenLogEntry.self,
            ImportedFile.self,
            DailyUsageRecordEntity.self,
            ProviderWindowDailyPeakEntity.self,
            TokenDailyRollup.self,
            EffortSessionRollup.self,
            TokenRollupState.self,
        ]
    }
}

typealias TokenDailyRollup = TokenUsageSchemaV3.TokenDailyRollup
typealias EffortSessionRollup = TokenUsageSchemaV3.EffortSessionRollup
typealias TokenRollupState = TokenUsageSchemaV3.TokenRollupState

extension TokenUsageSchemaV3 {
    /// `TokenLogEntry` totals for one local day and one model, maintained by `TokenUsageImporter`.
    ///
    /// `dayStart` is local midnight in the time zone recorded in `TokenRollupState`. Rows are only
    /// trusted while that state is current; otherwise readers fall back to `TokenLogEntry`.
    @Model
    final class TokenDailyRollup {
        #Index<TokenDailyRollup>([\.dayStart])

        var dayStart: Date
        var modelName: String
        var inputTokens: Int
        var outputTokens: Int
        var cacheCreationTokens: Int
        var cacheCreation1hTokens: Int
        var cacheReadTokens: Int
        var costUSD: Double
        /// Rows with more than zero tokens. Wrapped counts requests only for those rows.
        var requestCount: Int
        /// Rows counted in `requestCount` that were served in fast mode.
        var fastModeRequestCount: Int
        /// Latest row timestamp, for the snapshot's `lastUsedAt`.
        var lastTimestamp: Date

        init(dayStart: Date, modelName: String, lastTimestamp: Date) {
            self.dayStart = dayStart
            self.modelName = modelName
            self.inputTokens = 0
            self.outputTokens = 0
            self.cacheCreationTokens = 0
            self.cacheCreation1hTokens = 0
            self.cacheReadTokens = 0
            self.costUSD = 0
            self.requestCount = 0
            self.fastModeRequestCount = 0
            self.lastTimestamp = lastTimestamp
        }
    }

    /// Requests of one Claude session at one effort level, maintained by `TokenUsageImporter`.
    ///
    /// Only rows `EffortUsageAggregator` would count: a non-empty trimmed session ID and not a
    /// subagent session. `effortLevelRaw` is nil for requests that carry no effort level.
    @Model
    final class EffortSessionRollup {
        #Index<EffortSessionRollup>([\.sessionID])

        var sessionID: String
        var effortLevelRaw: String?
        var requestCount: Int
        var latestTimestamp: Date

        init(sessionID: String, effortLevelRaw: String?, requestCount: Int, latestTimestamp: Date) {
            self.sessionID = sessionID
            self.effortLevelRaw = effortLevelRaw
            self.requestCount = requestCount
            self.latestTimestamp = latestTimestamp
        }
    }

    /// The single row that says the rollups are complete, and in which time zone `dayStart` was
    /// computed. It lives in the store, not in defaults, so a replaced or in-memory store never
    /// claims rollups it doesn't have.
    @Model
    final class TokenRollupState {
        var version: Int
        var timeZoneIdentifier: String
        var builtAt: Date

        init(version: Int, timeZoneIdentifier: String, builtAt: Date) {
            self.version = version
            self.timeZoneIdentifier = timeZoneIdentifier
            self.builtAt = builtAt
        }
    }
}

/// V1 → V2 adds the `timestamp` index to existing stores. An index doesn't change the version
/// hash, so neither an unversioned container nor this stage alone migrates them; the stage only
/// runs because of the `hashModifier` on `TokenLogEntry.timestamp`. Verified against a copy of a
/// 77k-row store: rows and integrity preserved, index created, second open is a no-op.
///
/// V2 → V3 only adds the rollup entities. They start empty; `TokenUsageImporter` backfills them
/// from `TokenLogEntry` on the first refresh.
nonisolated enum TokenUsageMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [TokenUsageSchemaV1.self, TokenUsageSchemaV2.self, TokenUsageSchemaV3.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: TokenUsageSchemaV1.self, toVersion: TokenUsageSchemaV2.self),
            .lightweight(fromVersion: TokenUsageSchemaV2.self, toVersion: TokenUsageSchemaV3.self),
        ]
    }
}
