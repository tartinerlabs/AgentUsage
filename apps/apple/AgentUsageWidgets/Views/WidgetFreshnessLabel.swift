//
//  WidgetFreshnessLabel.swift
//  AgentUsageWidgets
//
//  Where the numbers come from and how fresh they are: "From your Mac, 2 min.
//  ago", or once stale, the absolute "From your Mac, as of 2:10 pm" with a
//  clock glyph. It stays secondary grey, because orange and red mean pace.
//  Widgets have no live view model to tell them they are offline, so staleness
//  is derived purely from how long ago the Mac published the snapshot.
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

    private var text: String {
        "From your Mac, \(entry.lastUpdatedDescription(for: resolvedFetchedAt))"
    }

    var body: some View {
        HStack(spacing: 3) {
            if isStale {
                Image(systemName: "clock.arrow.circlepath")
                    .imageScale(.small)
            }
            Text(text)
        }
        .font(font)
        // Freshness is neutral: orange and red belong to pace.
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isStale ? "Showing stale data" : "Last updated")
        .accessibilityValue(text)
    }
}
