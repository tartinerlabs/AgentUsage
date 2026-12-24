//
//  NotificationSettings.swift
//  AgentUsage
//
//  User-configurable notification preferences
//

import Foundation
import AgentUsageKit

/// Where a limit's alerts start. Every higher level alerts too.
nonisolated enum AlertLevel: Int, Codable, CaseIterable, Identifiable, Sendable {
    case off = 0
    case atLimit = 100
    case from75 = 75
    case from50 = 50
    case from25 = 25

    var id: Self { self }

    var title: String {
        switch self {
        case .off: "Off"
        case .atLimit: "At the limit"
        case .from75, .from50, .from25: "From \(rawValue)%"
        }
    }

    /// The percentages that send an alert, lowest first.
    var thresholds: [Int] {
        self == .off ? [] : [25, 50, 75, 100].filter { $0 >= rawValue }
    }
}

/// User-configurable notification settings
nonisolated struct NotificationSettings: Codable, Equatable, Sendable {
    /// Only the limits the user changed, keyed by provider and window.
    private var levels: [String: AlertLevel] = [:]

    /// Whether to alert when a nearly full limit resets
    var notifyOnReset = true

    /// Whether to send a notification when extra usage starts
    var notifyExtraUsage = true

    /// Where alerts start for one of a provider's limits. New limits start at 25%.
    subscript(provider: Provider, window: UsageWindowID) -> AlertLevel {
        get { levels[Self.key(provider, window)] ?? .from25 }
        set { levels[Self.key(provider, window)] = newValue }
    }

    private static func key(_ provider: Provider, _ window: UsageWindowID) -> String {
        "\(provider.rawValue).\(window.rawValue)"
    }

    init(notifyOnReset: Bool = true, notifyExtraUsage: Bool = true) {
        self.notifyOnReset = notifyOnReset
        self.notifyExtraUsage = notifyExtraUsage
    }

    /// Earlier versions stored one list of levels for every limit, which no screen could change.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        levels = try container.decodeIfPresent([String: AlertLevel].self, forKey: .levels) ?? [:]
        notifyOnReset = try container.decodeIfPresent(Bool.self, forKey: .notifyOnReset) ?? true
        notifyExtraUsage = try container.decodeIfPresent(Bool.self, forKey: .notifyExtraUsage) ?? true
    }

    // MARK: - Persistence

    private static let storageKey = "notificationSettings"

    /// Load settings from UserDefaults
    static func load(defaults: UserDefaults = .standard) -> NotificationSettings {
        guard let data = defaults.data(forKey: storageKey),
              let settings = try? JSONDecoder().decode(NotificationSettings.self, from: data) else {
            return NotificationSettings()
        }
        return settings
    }

    /// Save settings to UserDefaults
    func save(defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: NotificationSettings.storageKey)
    }
}
