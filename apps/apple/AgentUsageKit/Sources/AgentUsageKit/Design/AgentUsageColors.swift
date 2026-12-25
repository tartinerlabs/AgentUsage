//
//  AgentUsageColors.swift
//  AgentUsageKit
//
//  Cross-target application color roles shared by the app and widgets.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Provider-neutral application colors from the AgentUsage design system.
///
/// Provider attribution is name + glyph. Usage severity remains on
/// ``UsageStatus/color``. These roles are for the app's own visual language, so
/// app and extension surfaces do not duplicate fixed RGB values.
public enum AgentUsageColors {
    /// Pacific Blue (`#7197D4`), sampled from the upper timefold surface.
    public static let iconPacificBlue = Color(red: 113 / 255, green: 151 / 255, blue: 212 / 255)

    /// Graphite (`#373A41`), sampled from the lower timefold surface.
    public static let iconGraphite = Color(red: 55 / 255, green: 58 / 255, blue: 65 / 255)

    /// Ice (`#F5F6F8`), sampled from the inner timefold highlight.
    public static let iconIce = Color(red: 245 / 255, green: 246 / 255, blue: 248 / 255)

    /// Warm off-white (`#FAF4EF`), the app-icon background field.
    public static let iconBackground = Color(red: 250 / 255, green: 244 / 255, blue: 239 / 255)

    /// Walnut (#79512F) keeps white purchase text legible in both appearances.
    /// Reserve it for Pro actions so usage indicators retain their own colours.
    public static let proAction = Color(red: 121 / 255, green: 81 / 255, blue: 47 / 255)

    /// Light Walnut (#D8AC84) for dark-mode links, feature icons and decorative tints.
    public static let proHighlight = Color(red: 216 / 255, green: 172 / 255, blue: 132 / 255)

    /// The neutral application tint: provider glyphs, plan badges, cost figures, and
    /// card fill/border. It is the system label colour, so it adapts to light, dark,
    /// and Increase Contrast, and leaves hue to the status colours alone.
    public static let usageProgress = Color.primary

    /// Pacific Blue (`#7197D4`), retained as an app-icon sample; not used by the UI.
    public static let brandSecondary = Color(red: 113 / 255, green: 151 / 255, blue: 212 / 255)

    /// Pampas (`#F4F3EE`), the light provider-neutral brand ground.
    public static let brandBackground = Color(red: 244 / 255, green: 243 / 255, blue: 238 / 255)

    /// Warm graphite (`#1E1F23`), the dark step of `widgetSurface`.
    public static let brandBackgroundDark = Color(red: 30 / 255, green: 31 / 255, blue: 35 / 255)

    /// The glance surface (widget container, Live Activity banner): Pampas
    /// (`#F4F3EE`) in light appearance, warm graphite (`#1E1F23`) in dark.
    public static let widgetSurface = dynamic(
        light: (244, 243, 238),
        dark: (30, 31, 35)
    )

    /// Dusty Plum, reserved for billed or over-limit usage: `#8B5E83` in light
    /// appearance, lifted to `#B98AB0` in dark so it keeps contrast.
    public static let extraUsageAccent = dynamic(
        light: (139, 94, 131),
        dark: (185, 138, 176)
    )

    /// Pacific Blue, darker in light appearance (`#3E68A8`) so it keeps contrast. Reserved for
    /// banked limit resets, which are not a pace. Not the system accent colour, which can be
    /// green, orange or red on the Mac.
    public static let limitReset = dynamic(
        light: (62, 104, 168),
        dark: (113, 151, 212)
    )

    /// A colour that follows the light/dark appearance of the view it is drawn in.
    private static func dynamic(
        light: (Double, Double, Double),
        dark: (Double, Double, Double)
    ) -> Color {
        #if canImport(UIKit)
        let lightColor = UIColor(red: light.0 / 255, green: light.1 / 255, blue: light.2 / 255, alpha: 1)
        let darkColor = UIColor(red: dark.0 / 255, green: dark.1 / 255, blue: dark.2 / 255, alpha: 1)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
        #elseif canImport(AppKit)
        let lightColor = NSColor(srgbRed: light.0 / 255, green: light.1 / 255, blue: light.2 / 255, alpha: 1)
        let darkColor = NSColor(srgbRed: dark.0 / 255, green: dark.1 / 255, blue: dark.2 / 255, alpha: 1)
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkColor : lightColor
        })
        #else
        return Color(red: light.0 / 255, green: light.1 / 255, blue: light.2 / 255)
        #endif
    }
}

/// Compatibility spelling retained for existing widget call sites.
public let extraUsageAccentColor = AgentUsageColors.extraUsageAccent
