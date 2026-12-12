//
//  WidgetLockedView.swift
//  AgentUsageWidgets
//
//  Widgets without Agent Usage Pro. Once the Mac has published usage, each
//  widget draws the user's own providers and bars with every figure hidden
//  and a Pro mark. Before that, Home Screen families show the gallery sample
//  with a "Sample" tag and Lock Screen accessories show only a lock. The
//  inline accessory always shows only a lock. Every locked widget opens the
//  paywall.
//

import AgentUsageKit
import SwiftUI
import WidgetKit

enum WidgetProLink {
    static let url = URL(string: "agentusage://pro")!
}

/// Home Screen: small, medium and large.
struct WidgetLockedHomeView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetEntry

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                medium
            case .systemLarge:
                large
            default:
                small
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sample widget")
        .accessibilityHint("Opens Agent Usage to unlock widgets with Agent Usage Pro")
        .widgetURL(WidgetProLink.url)
    }

    @ViewBuilder
    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let provider = entry.provider {
                WidgetProviderIdentity(provider: provider, font: .widgetFootnote)
            }
            if let usage = entry.selectedWindow {
                HStack(spacing: 4) {
                    Text(usage.limitName)
                        .font(.widgetCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    WidgetSampleTag()
                }
                .padding(.top, 2)
                WidgetPercentText(usage: usage, style: .largeTitle)
                    .padding(.top, 2)
                WidgetRedactablePaceBar(usage: usage, now: entry.date)
                    .padding(.top, 6)
            }
            Spacer(minLength: 4)
            // The full "Unlock in Agent Usage" does not fit the small width.
            WidgetUnlockLabel(title: "Unlock Pro")
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                WidgetSampleTag()
                Spacer(minLength: 8)
                WidgetUnlockLabel()
            }
            MediumWidgetView(entry: entry)
        }
    }

    private var large: some View {
        // Spacing matches the unlocked Large widget.
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Usage")
                    .font(.headline)
                Spacer(minLength: 8)
                WidgetSampleTag()
            }
            WidgetSampleRows(entry: entry)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 4) {
                Text("Widgets are part of Agent Usage Pro")
                    .font(.widgetFootnote)
                    .fontWeight(.semibold)
                Text("A one-time purchase. Your usage replaces this sample.")
                    .font(.widgetCaption)
                    .foregroundStyle(.secondary)
            }
            WidgetUnlockLabel()
        }
    }
}

/// The unlocked widget with every figure hidden and a Pro badge in the
/// corner: the user's own providers, windows and bars, so it reads as their
/// widget, waiting. Lock Screen accessories put "Pro" in the figure's place
/// instead of a badge.
struct WidgetLockedPreview<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder let content: Content

    var body: some View {
        content
            .environment(\.hidesUsageFigures, true)
            .overlay(alignment: .topTrailing) {
                // Large shows the badge in its header instead. Medium's rows
                // fill its height, so its badge sits up in the corner margin,
                // clear of the first bar.
                if family == .systemSmall {
                    WidgetProBadge()
                } else if family == .systemMedium {
                    WidgetProBadge()
                        .offset(x: 6, y: -9)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your usage, locked")
            .accessibilityHint("Opens Agent Usage to unlock widgets with Agent Usage Pro")
            .widgetURL(WidgetProLink.url)
    }
}

/// "✦ Pro" on the accent: the one mark a locked widget carries. Custom:
/// WidgetKit has no badge control.
struct WidgetProBadge: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "sparkles")
                .imageScale(.small)
            Text("Pro")
        }
        .font(.widgetCaption2)
        .fontWeight(.semibold)
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.tint, in: .capsule)
        .widgetAccentable()
    }
}

/// The first provider's windows as the Large widget's full-width rows, so a
/// sample or placeholder lines up with its header the way the unlocked Large
/// widget does.
struct WidgetSampleRows: View {
    let entry: WidgetEntry

    var body: some View {
        if let glance = entry.glanceWindows.first {
            let others = entry.liveWindows(for: glance.provider)
                .filter { $0.windowID != glance.window.windowID }
            let shown = Array(([glance.window] + others).prefix(3))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(shown.enumerated()), id: \.element.windowID) { index, usage in
                    WidgetUsageRow(
                        provider: index == 0 ? glance.provider : nil,
                        usage: usage,
                        pace: entry.pace(
                            for: usage,
                            provider: glance.provider,
                            fetchedAt: glance.fetchedAt,
                            shown: shown
                        ),
                        now: entry.date
                    )
                }
            }
        }
    }
}

/// Lock Screen: circular, rectangular and inline. No sample numbers: an
/// accessory is too small to label them as a sample.
struct WidgetLockedAccessoryView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Label("Agent Usage Pro", systemImage: "lock.fill")
                        .font(.headline)
                        .widgetAccentable()
                    Text("Unlock in Agent Usage")
                        .font(.caption)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .accessoryInline:
                Text("\(Image(systemName: "lock.fill")) Unlock Agent Usage Pro")
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: "lock.fill")
                            .font(.body)
                        Text("Pro")
                            .font(.caption2)
                            .fontWeight(.semibold)
                    }
                    .widgetAccentable()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Agent Usage Pro locked")
        .accessibilityHint("Opens Agent Usage to unlock Lock Screen widgets")
        .widgetURL(WidgetProLink.url)
    }
}

/// A small neutral capsule. Custom: WidgetKit has no badge control.
struct WidgetSampleTag: View {
    var body: some View {
        Text("Sample")
            .font(.widgetCaption2)
            .fontWeight(.semibold)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.fill.tertiary, in: .capsule)
    }
}

struct WidgetUnlockLabel: View {
    var title: LocalizedStringKey = "Unlock in Agent Usage"

    var body: some View {
        Label(title, systemImage: "lock.fill")
            .font(.widgetCaption)
            .fontWeight(.semibold)
            .foregroundStyle(.tint)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

#if DEBUG
private func lockedPreviewEntry(now: Date = .now) -> WidgetEntry {
    WidgetTimelineLoader.lockedEntry(
        snapshots: WidgetEntry.preview().snapshots,
        selection: nil,
        now: now
    )
}

private func lockedSampleEntry(now: Date = .now) -> WidgetEntry {
    WidgetTimelineLoader.lockedEntry(snapshots: [], selection: nil, now: now)
}

#Preview("Locked — Small", as: .systemSmall) {
    AgentUsageWidgets()
} timeline: {
    lockedPreviewEntry()
}

#Preview("Locked — Medium", as: .systemMedium) {
    AgentUsageWidgets()
} timeline: {
    lockedPreviewEntry()
}

#Preview("Locked — Large", as: .systemLarge) {
    AgentUsageWidgets()
} timeline: {
    lockedPreviewEntry()
}

#Preview("Locked — Rectangular", as: .accessoryRectangular) {
    AgentUsageLockScreenWidget()
} timeline: {
    lockedPreviewEntry()
}

#Preview("Locked — Circular", as: .accessoryCircular) {
    AgentUsageLockScreenWidget()
} timeline: {
    lockedPreviewEntry()
}

#Preview("Locked sample — Medium", as: .systemMedium) {
    AgentUsageWidgets()
} timeline: {
    lockedSampleEntry()
}

#Preview("Locked sample — Rectangular", as: .accessoryRectangular) {
    AgentUsageLockScreenWidget()
} timeline: {
    lockedSampleEntry()
}
#endif
