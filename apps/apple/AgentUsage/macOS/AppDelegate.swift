//
//  AppDelegate.swift
//  AgentUsage
//
//  Created by Tartiner Labs on 3/1/26.
//

#if os(macOS)
import AgentUsageKit
import AppKit
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var windowObservers: [NSObjectProtocol] = []
    private var statusItemRightClickMonitor: Any?
    private var didAttachStatusItemMenuRecognizer = false
    /// The provider of an alert the user opened, until its page is shown. Opening one can launch
    /// the app, before anything listens for the `.showDashboard` that also names it.
    var openedAlertProvider: Provider?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupWindowObservers()
        installStatusItemMenu()
        updateActivationPolicy()

        // Set notification delegate to show banners even when app is in foreground
        UNUserNotificationCenter.current().delegate = self

        Analytics.capture(.appLaunched, ["platform": "macOS"])
    }

    /// Closes the dashboard and onboarding windows, leaving the menu bar extra running.
    static func closeMainWindows() {
        for window in NSApp.windows where window.isVisible && !isMenuBarExtraWindow(window) {
            window.close()
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Show banner and play sound even when app is in foreground
        [.banner, .sound]
    }

    // Not the async version, which calls back off the main thread.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        openedAlertProvider = NotificationService.provider(in: response.notification.request.content.userInfo)
        NotificationCenter.default.post(name: .showDashboard, object: openedAlertProvider)
        completionHandler()
    }

    private func setupWindowObservers() {
        let didBecomeVisible = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // `queue: .main` guarantees main-thread delivery, but the closure is
            // `@Sendable` and so nonisolated to the compiler. Assert the isolation we
            // already have rather than hopping and losing ordering.
            MainActor.assumeIsolated {
                self?.attachStatusItemMenuRecognizerIfNeeded()
                self?.updateActivationPolicy()
            }
        }

        let willClose = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // Delay to allow window to actually close
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    MainActor.assumeIsolated {
                        self?.updateActivationPolicy()
                    }
                }
            }
        }

        windowObservers = [didBecomeVisible, willClose]
    }

    private func updateActivationPolicy() {
        let hasVisibleWindows = NSApp.windows.contains { window in
            window.isVisible && !isMenuBarExtraWindow(window)
        }

        let newPolicy: NSApplication.ActivationPolicy = hasVisibleWindows ? .regular : .accessory

        if NSApp.activationPolicy() != newPolicy {
            NSApp.setActivationPolicy(newPolicy)

            // When switching to regular, activate the app to show menu bar
            if newPolicy == .regular {
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    private func isMenuBarExtraWindow(_ window: NSWindow) -> Bool {
        Self.isMenuBarExtraWindow(window)
    }

    static func isMenuBarExtraWindow(_ window: NSWindow) -> Bool {
        // MenuBarExtra windows have specific characteristics
        let className = String(describing: type(of: window))
        return className.contains("MenuBarExtra") ||
               className.contains("StatusBar") ||
               window.level == .statusBar ||
               window.styleMask.contains(.borderless) && window.frame.height < 50
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ application: NSApplication) -> Bool {
        false
    }

    // MARK: - Status item menu

    /// SwiftUI `MenuBarExtra` has no context-menu API, so right-click on the status
    /// item is observed here and presents the status item menu (Refresh, Open
    /// Dashboard, Settings…, Quit). Left-click still opens the popover.
    private func installStatusItemMenu() {
        statusItemRightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown]) { [weak self] event in
            // `NSEvent` is explicitly non-Sendable, so it cannot be the generic
            // result of `assumeIsolated`. Decide on the main actor, then hand the
            // event back (or swallow it) outside the isolated region.
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, Self.isStatusItemEvent(event) else { return false }
                self.popStatusItemMenu(with: event)
                return true
            }
            return consumed ? nil : event
        }
        attachStatusItemMenuRecognizerIfNeeded()
        DispatchQueue.main.async { [weak self] in
            self?.attachStatusItemMenuRecognizerIfNeeded()
        }
    }

    private func attachStatusItemMenuRecognizerIfNeeded() {
        guard !didAttachStatusItemMenuRecognizer else { return }
        guard let button = Self.findStatusBarButton() else { return }

        let recognizer = NSClickGestureRecognizer(target: self, action: #selector(handleStatusItemRightClick(_:)))
        recognizer.buttonMask = 1 << 1
        recognizer.numberOfClicksRequired = 1
        button.addGestureRecognizer(recognizer)
        didAttachStatusItemMenuRecognizer = true
    }

    @objc private func handleStatusItemRightClick(_ sender: NSClickGestureRecognizer) {
        guard sender.state == .ended, let view = sender.view else { return }
        Self.makeStatusItemMenu(target: self).popUp(positioning: nil, at: sender.location(in: view), in: view)
    }

    // The status item menu has no SwiftUI environment, so its actions post
    // notifications that the MenuBarExtra label's tasks in `AgentUsageApp` handle
    // with the same view model, tab selection, and `openWindow` the popover uses.

    @objc func refreshFromStatusItemMenu(_ sender: Any?) {
        NotificationCenter.default.post(name: .refreshUsageRequested, object: nil)
    }

    @objc func showAboutFromStatusItemMenu(_ sender: Any?) {
        Self.showAboutPanel()
    }

    @objc func openDashboardFromStatusItemMenu(_ sender: Any?) {
        NotificationCenter.default.post(name: .showDashboard, object: nil)
    }

    @objc func openSettingsFromStatusItemMenu(_ sender: Any?) {
        NotificationCenter.default.post(name: .showSettings, object: nil)
    }

    private static func findStatusBarButton() -> NSStatusBarButton? {
        for window in NSApp.windows {
            if let button = findStatusBarButton(in: window.contentView) {
                return button
            }
        }
        return nil
    }

    private static func findStatusBarButton(in view: NSView?) -> NSStatusBarButton? {
        guard let view else { return nil }
        if let button = view as? NSStatusBarButton { return button }
        for subview in view.subviews {
            if let button = findStatusBarButton(in: subview) {
                return button
            }
        }
        return nil
    }

    private static func isStatusItemEvent(_ event: NSEvent) -> Bool {
        guard let window = event.window else { return false }
        let className = String(describing: type(of: window))
        if className.contains("NSStatusBarWindow") { return true }
        if window.contentView is NSStatusBarButton { return true }
        if window.contentView?.hitTest(event.locationInWindow) is NSStatusBarButton { return true }
        return false
    }

    private func popStatusItemMenu(with event: NSEvent) {
        guard let view = event.window?.contentView else { return }
        NSMenu.popUpContextMenu(Self.makeStatusItemMenu(target: self), with: event, for: view)
    }

    /// Builds the status item's right-click menu. About, Refresh, Open Window,
    /// and Settings… dispatch to `target`; Quit goes to `NSApplication` through
    /// the responder chain, as before. About lives here as well as in the app
    /// menu because the app menu exists only while a window is open.
    static func makeStatusItemMenu(target: AppDelegate?) -> NSMenu {
        let menu = NSMenu()

        let about = NSMenuItem(
            title: "About \(Constants.appDisplayName)",
            action: #selector(AppDelegate.showAboutFromStatusItemMenu(_:)),
            keyEquivalent: ""
        )
        about.target = target
        menu.addItem(about)

        menu.addItem(.separator())

        let refresh = NSMenuItem(
            title: "Refresh",
            action: #selector(AppDelegate.refreshFromStatusItemMenu(_:)),
            keyEquivalent: ""
        )
        refresh.target = target
        menu.addItem(refresh)

        let dashboard = NSMenuItem(
            title: "Open Window",
            action: #selector(AppDelegate.openDashboardFromStatusItemMenu(_:)),
            keyEquivalent: ""
        )
        dashboard.target = target
        menu.addItem(dashboard)

        // Matches the app menu's Settings command (⌘,).
        let settings = NSMenuItem(
            title: "Settings…",
            action: #selector(AppDelegate.openSettingsFromStatusItemMenu(_:)),
            keyEquivalent: ","
        )
        settings.keyEquivalentModifierMask = .command
        settings.target = target
        menu.addItem(settings)

        menu.addItem(.separator())

        menu.addItem(NSMenuItem(
            title: "Quit \(Constants.appDisplayName)",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: ""
        ))
        return menu
    }

    // MARK: - About panel

    static let repositoryURL = URL(string: "https://github.com/tartinerlabs/AgentUsage")!
    static let issuesURL = URL(string: "https://github.com/tartinerlabs/AgentUsage/issues")!

    /// Shows the standard About panel with the app's credits. AppKit supplies the
    /// icon, name, version and build, and the copyright from
    /// `NSHumanReadableCopyright`. The app is activated first because a Release
    /// build runs as an `LSUIElement` agent and the panel would open behind the
    /// frontmost app.
    static func showAboutPanel() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: aboutPanelCredits()])
    }

    /// The About panel credits: the tagline, the GitHub Repository, Report an
    /// Issue and Privacy Policy links, and the not-affiliated disclaimer, centred in the small
    /// system font.
    static func aboutPanelCredits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.paragraphSpacing = 6
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

        func text(_ string: String, color: NSColor = .labelColor) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph,
            ])
        }

        func link(_ title: String, to url: URL) -> NSAttributedString {
            NSAttributedString(string: title, attributes: [
                .font: font,
                .link: url,
                .paragraphStyle: paragraph,
            ])
        }

        let credits = NSMutableAttributedString()
        credits.append(text("A local-first usage monitor for AI coding tools.\n"))
        credits.append(link("GitHub Repository", to: repositoryURL))
        credits.append(text("   "))
        credits.append(link("Report an Issue", to: issuesURL))
        credits.append(text("   "))
        credits.append(link("Privacy Policy", to: Constants.privacyPolicyURL))
        credits.append(text("\n"))
        credits.append(text(Constants.notAffiliatedDisclaimer, color: .secondaryLabelColor))
        return credits
    }
}
#endif
