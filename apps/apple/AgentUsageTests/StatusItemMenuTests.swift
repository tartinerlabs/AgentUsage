//
//  StatusItemMenuTests.swift
//  AgentUsageTests
//

#if os(macOS)
import AppKit
import Testing
@testable import AgentUsage

@Suite("Status Item Menu")
@MainActor
struct StatusItemMenuTests {
    @Test("Right-click menu lists About, Refresh, Open Window, Settings, then Quit")
    func menuItemsInOrder() {
        let menu = AppDelegate.makeStatusItemMenu(target: nil)

        #expect(menu.items.map(\.title) == [
            "About \(Constants.appDisplayName)",
            "",
            "Refresh",
            "Open Window",
            "Settings…",
            "",
            "Quit \(Constants.appDisplayName)",
        ])
        #expect(menu.items[1].isSeparatorItem)
        #expect(menu.items[5].isSeparatorItem)
    }

    @Test("Items dispatch to the delegate's actions and Quit terminates")
    func menuItemActions() {
        let delegate = AppDelegate()
        let menu = AppDelegate.makeStatusItemMenu(target: delegate)

        #expect(menu.items[0].action == #selector(AppDelegate.showAboutFromStatusItemMenu(_:)))
        #expect(menu.items[2].action == #selector(AppDelegate.refreshFromStatusItemMenu(_:)))
        #expect(menu.items[3].action == #selector(AppDelegate.openDashboardFromStatusItemMenu(_:)))
        #expect(menu.items[4].action == #selector(AppDelegate.openSettingsFromStatusItemMenu(_:)))
        #expect(menu.items[6].action == #selector(NSApplication.terminate(_:)))
        for index in [0, 2, 3, 4] {
            #expect(menu.items[index].target === delegate)
        }
    }

    @Test("Settings uses the app's Command-comma shortcut")
    func settingsKeyEquivalent() {
        let settings = AppDelegate.makeStatusItemMenu(target: nil).items[4]

        #expect(settings.keyEquivalent == ",")
        #expect(settings.keyEquivalentModifierMask == .command)
    }

    @Test("About credits carry the tagline, the three links and the provider disclaimer")
    func aboutPanelCredits() {
        let credits = AppDelegate.aboutPanelCredits()
        let string = credits.string

        #expect(string.contains("A local-first usage monitor for AI coding tools."))
        #expect(string.contains("Anthropic PBC"))
        #expect(string.contains("OpenAI"))
        #expect(!string.contains("Anysphere"))
        #expect(!string.contains("xAI"), "Grok is held back from 1.0")
        #expect(string.contains("not affiliated with or endorsed by any of them"))

        var links: [String: URL] = [:]
        credits.enumerateAttribute(.link, in: NSRange(location: 0, length: credits.length)) { value, range, _ in
            if let url = value as? URL {
                links[(string as NSString).substring(with: range)] = url
            }
        }
        #expect(links == [
            "GitHub Repository": AppDelegate.repositoryURL,
            "Report an Issue": AppDelegate.issuesURL,
            "Privacy Policy": Constants.privacyPolicyURL,
        ])
    }
}
#endif
