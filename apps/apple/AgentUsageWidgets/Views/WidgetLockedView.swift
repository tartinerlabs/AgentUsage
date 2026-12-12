//
//  WidgetLockedView.swift
//  AgentUsageWidgets
//
//  Widgets without Agent Usage Pro. Once the Mac has published usage, each
//  widget draws the user's own usage blurred under a lock, so the numbers
//  can't be read. Before that, Home Screen families show the gallery sample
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

/// The unlocked widget, blurred past reading, under a lock badge. Custom:
/// WidgetKit has no locked-content treatment.
struct WidgetLockedPreview<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder let content: Content

    var body: some View {
        content
            .blur(radius: isAccessory ? 4 : 5)
            .overlay { badge }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your usage, locked")
            .accessibilityHint("Opens Agent Usage to unlock widgets with Agent Usage Pro")
            .widgetURL(WidgetProLink.url)
    }

    private var isAccessory: Bool {
        family == .accessoryCircular || family == .accessoryRectangular
    }

    @ViewBuilder
    private var badge: some View {
        switch family {
        case .accessoryRectangular:
            // A word beside the lock, so the blur doesn't read as the
            // system hiding data while the phone is locked.
            Label("Pro", systemImage: "lock.fill")
                .font(.headline)
                .widgetAccentable()
        case .accessoryCircular:
            Image(systemName: "lock.fill")
                .font(.body)
                .widgetAccentable()
        case .systemLarge:
            // Room to say what Pro costs, as the sample version does.
            VStack(spacing: 2) {
                WidgetUnlockLabel(title: "Unlock Pro in Agent Usage")
                Text("A one-time purchase")
                    .font(.widgetCaption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.thinMaterial, in: .rect(cornerRadius: 14))
        case .systemSmall:
            // The full title does not fit the small width.
            unlockCapsule(title: "Unlock Pro")
        default:
            unlockCapsule(title: "Unlock Pro in Agent Usage")
        }
    }

    private func unlockCapsule(title: LocalizedStringKey) -> some View {
        WidgetUnlockLabel(title: title)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.thinMaterial, in: .capsule)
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
