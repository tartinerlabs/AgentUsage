import Foundation
import PostHog

/// Anonymous product analytics sent to PostHog's EU region.
///
/// Nothing is sent from Debug or DebugCloud builds, under XCTest, when the build has no
/// `POSTHOG_PROJECT_TOKEN`, or after the user turns off "Share Anonymous Analytics".
/// Events never carry tokens, paths, account names or usage figures, and the SDK never
/// identifies the user, so PostHog creates no person profiles.
enum Analytics {
    enum Event: String {
        case appLaunched = "app_launched"
        case onboardingCompleted = "onboarding_completed"
        case providerConnected = "provider_connected"
        case settingChanged = "setting_changed"
        case liveActivityPinned = "live_activity_pinned"
        case wrappedShared = "wrapped_shared"
        case paywallViewed = "paywall_viewed"
        case proPurchased = "pro_purchased"
        case purchaseRestored = "purchase_restored"
    }

    /// `UserDefaults.standard` key behind the Settings toggle. Defaults to on.
    static let enabledKey = "analyticsEnabled"

    private static var isConfigured = false

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// Call once at launch, before any `capture`. Does nothing while the user has
    /// analytics turned off, so an opted-out app never contacts PostHog.
    static func setUp() {
        #if !DEBUG
        guard !isConfigured, isEnabled,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              let token = Bundle.main.object(forInfoDictionaryKey: "PostHogProjectToken") as? String,
              !token.isEmpty else { return }

        let config = PostHogConfig(projectToken: token, host: "https://eu.i.posthog.com")
        config.personProfiles = .identifiedOnly
        config.disableGeoIp = true
        config.preloadFeatureFlags = false
        config.captureApplicationLifecycleEvents = false
        config.captureScreenViews = false
        // No swizzling: no autocapture, and the SDK stays out of the APNs and
        // notification-centre delegates that CloudKit sync and alerts rely on.
        config.enableSwizzling = false
        config.capturePushNotificationSubscriptions = false
        config.capturePushNotificationOpened = false
        #if os(iOS)
        config.surveys = false
        #endif
        PostHogSDK.shared.setup(config)
        isConfigured = true
        // The SDK restores an opt-out persisted by an earlier session; the toggle is on.
        PostHogSDK.shared.optIn()
        #endif
    }

    /// Applies the Settings toggle.
    static func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: enabledKey)
        if !isConfigured {
            if enabled { setUp() }
        } else if enabled {
            PostHogSDK.shared.optIn()
        } else {
            PostHogSDK.shared.optOut()
        }
    }

    static func capture(_ event: Event, _ properties: [String: Any] = [:]) {
        guard isConfigured, isEnabled else { return }
        PostHogSDK.shared.capture(event.rawValue, properties: properties)
    }
}
