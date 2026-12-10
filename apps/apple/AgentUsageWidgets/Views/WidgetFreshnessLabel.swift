//
//  WidgetFreshnessLabel.swift
//  AgentUsageWidgets
//
//  Mirrors the app's `LastUpdatedLabel`: a compact "Updated X ago" that gains
//  a clock glyph once the data is stale. It stays secondary grey, because
//  orange and red mean pace. Widgets have no live view
//  model to tell them they are offline, so staleness is derived purely from how
//  long ago the Mac published the snapshot.
//

import AgentUsageKit
import SwiftUI

struct WidgetFreshnessLabel: View {
    let entry: WidgetEntry
    var fetchedAt: Date?
    var font: Font = .widgetCaption2

    init(entry: WidgetEntry, fetchedAt: Date? = nil, font: Font = .widgetCaption2) {
        self.entry = entry
        self.fetchedAt = fetchedAt
        self.font = font
    }

    private var resolvedFetchedAt: Date? {
        fetchedAt ?? entry.providerSnapshot?.fetchedAt
    }

    private var isStale: Bool {
        entry.isStale(fetchedAt: resolvedFetchedAt)
    }

    private var lastUpdated: String {
        entry.lastUpdatedDescription(for: resolvedFetchedAt)
    }

    var body: some View {
        HStack(spacing: 3) {
            if isStale {
                Image(systemName: "clock.arrow.circlepath")
            }
            Text("Updated \(lastUpdated)")
        }
        .font(font)
        // Freshness is neutral: orange and red belong to pace.
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isStale ? "Showing stale data" : "Last updated")
        .accessibilityValue("Updated \(lastUpdated)")
    }
}
