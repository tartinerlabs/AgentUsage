//
//  TestUserDefaults.swift
//  AgentUsageTests
//

import Foundation
import Synchronization

/// An isolated, empty `UserDefaults` suite.
///
/// Suite names are reused, never random: every new name leaves a plist behind and
/// makes `cfprefsd` open the preferences folder again. Hundreds of names can use up
/// its file descriptors, and then no app on the Mac can read or save its settings.
final class TestUserDefaults {
    let defaults: UserDefaults

    private let suiteName: String

    /// Suites handed out so far. The index is part of the name, and a suite is free
    /// once its `UserDefaults` is gone, because tests can outlive this wrapper by
    /// passing on only `TestUserDefaults().defaults`.
    private static let suites = Mutex<[WeakDefaults]>([])

    init() {
        (suiteName, defaults) = Self.suites.withLock { suites in
            let index = suites.firstIndex { $0.defaults == nil } ?? suites.count
            let suiteName = "com.tartinerlabs.AgentUsageTests.\(index)"
            guard let defaults = UserDefaults(suiteName: suiteName) else {
                fatalError("Could not create isolated UserDefaults suite")
            }
            defaults.removePersistentDomain(forName: suiteName)
            if index == suites.count {
                suites.append(WeakDefaults(defaults: defaults))
            } else {
                suites[index] = WeakDefaults(defaults: defaults)
            }
            return (suiteName, defaults)
        }
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }
}

private struct WeakDefaults {
    weak var defaults: UserDefaults?
}
