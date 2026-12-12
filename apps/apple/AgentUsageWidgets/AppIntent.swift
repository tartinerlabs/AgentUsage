//
//  AppIntent.swift
//  AgentUsageWidgets
//

import AgentUsageKit
import AppIntents
import Foundation
import WidgetKit

/// Legacy Claude configuration values retained so existing widgets keep their
/// selected window. The parameter is omitted from `parameterSummary`, so new
/// configuration sheets expose only the provider-neutral entity picker.
enum MetricType: String, AppEnum {
    case session
    case opus
    case sonnet
    case design
    case fable

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Metric")

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .session: DisplayRepresentation(title: "Current session (5h)"),
        .opus: DisplayRepresentation(title: "All models (7d)"),
        .sonnet: DisplayRepresentation(title: "Sonnet (7d)"),
        .design: DisplayRepresentation(title: "Claude Design (7d)"),
        .fable: DisplayRepresentation(title: "Fable (7d)"),
    ]
}

/// A provider/window pair offered in the widget configuration sheet.
///
/// The identifier includes the provider because providers may use the same
/// window ID. The remaining fields let WidgetKit preserve the selection without
/// reducing dynamic Grok and Antigravity windows to `UsageWindowType.custom`.
struct WidgetUsageWindowEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Usage Window")
    static let defaultQuery = WidgetUsageWindowQuery()

    let id: String
    let providerRawValue: String
    let windowIDRawValue: String
    let displayName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(displayName)",
            subtitle: "\(provider?.displayName ?? "Unknown provider")"
        )
    }

    var provider: AgentUsageKit.Provider? {
        AgentUsageKit.Provider(rawValue: providerRawValue)
    }

    var selection: UsageActivitySelection? {
        guard let provider else { return nil }
        return UsageActivitySelection(
            provider: provider,
            windowID: UsageWindowID(rawValue: windowIDRawValue)
        )
    }

    init(provider: AgentUsageKit.Provider, window: UsageWindow) {
        id = Self.identifier(provider: provider, windowID: window.windowID)
        providerRawValue = provider.rawValue
        windowIDRawValue = window.windowID.rawValue
        displayName = window.displayName
    }

    /// Rebuild enough identity to preserve an existing configuration when its
    /// provider cache is temporarily absent. The real display name replaces this
    /// fallback as soon as the next provider snapshot arrives.
    init?(identifier: String) {
        guard let separator = identifier.firstIndex(of: "/") else { return nil }
        let providerValue = String(identifier[..<separator])
        let windowValue = String(identifier[identifier.index(after: separator)...])
        guard AgentUsageKit.Provider(rawValue: providerValue) != nil,
              !windowValue.isEmpty else {
            return nil
        }

        id = identifier
        providerRawValue = providerValue
        windowIDRawValue = windowValue
        displayName = UsageWindowType(rawValue: windowValue)?.displayName ?? "Usage"
    }

    private static func identifier(
        provider: AgentUsageKit.Provider,
        windowID: UsageWindowID
    ) -> String {
        "\(provider.rawValue)/\(windowID.rawValue)"
    }
}

struct WidgetUsageWindowQuery: EntityQuery {
    func entities(for identifiers: [WidgetUsageWindowEntity.ID]) async throws -> [WidgetUsageWindowEntity] {
        // Snapshot data can repeat a window ID; keep the first instead of trapping.
        let knownEntities = Dictionary(
            entities(includeExpired: true).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return identifiers.compactMap { identifier in
            knownEntities[identifier] ?? WidgetUsageWindowEntity(identifier: identifier)
        }
    }

    func suggestedEntities() async throws -> [WidgetUsageWindowEntity] {
        let snapshots = await WidgetTimelineLoader.currentSnapshots()
        return entities(in: snapshots, includeExpired: false)
    }

    private func entities(
        in snapshots: [ProviderUsageSnapshot]? = nil,
        includeExpired: Bool
    ) -> [WidgetUsageWindowEntity] {
        let now = Date()
        let providerSnapshots = snapshots ?? WidgetDataStorage.shared.loadProviderSnapshots()
        return providerSnapshots.flatMap { snapshot in
            snapshot.windows
                .filter { includeExpired || !$0.isExpired(from: now) }
                .map { WidgetUsageWindowEntity(provider: snapshot.provider, window: $0) }
        }
    }
}

struct ConfigurationAppIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Select Usage Window"
    static let description = IntentDescription(
        "Choose a window for Small and Lock Screen widgets, or leave it empty to follow the most urgent one. Medium and Large widgets show every provider, with the chosen one first."
    )

    /// Kept under its original property name and raw enum values so WidgetKit can
    /// decode configurations created by earlier app versions.
    @Parameter(title: "Legacy Claude Metric", default: .session)
    var metric: MetricType

    /// Optional so a widget can be added before the Mac has published data.
    /// Unconfigured widgets resolve to the most urgent live window.
    @Parameter(
        title: "Usage Window",
        description: "Leave empty to follow whichever window is most urgent. In Medium and Large widgets, the chosen provider is listed first."
    )
    var usageWindow: WidgetUsageWindowEntity?

    static var parameterSummary: some ParameterSummary {
        Summary {
            \.$usageWindow
        }
    }

    var selection: UsageActivitySelection? {
        if let selection = usageWindow?.selection {
            return selection
        }
        // Old widgets encoded a Claude metric and never received a usageWindow.
        // Honor a non-default metric so those configurations keep their window.
        guard metric != .session else { return nil }
        return UsageActivitySelection(
            provider: .claude,
            windowID: UsageWindowID(rawValue: metric.rawValue)
        )
    }
}
