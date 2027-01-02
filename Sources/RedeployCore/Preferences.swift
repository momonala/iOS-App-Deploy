import Foundation
import Observation

/// The saved preferences. Renaming a key resets that preference.
@MainActor
@Observable
public final class Preferences {
    enum Key {
        static let skippedApps = "skippedApps"
        static let lastRefresh = "lastRefresh"
        static let registeredLoginItem = "registeredLoginItem"
    }

    public var skippedApps: Set<String> { didSet { defaults.set(skippedApps.sorted(), forKey: Key.skippedApps) } }
    public var lastRefresh: Date? { didSet { defaults.set(lastRefresh, forKey: Key.lastRefresh) } }
    public var registeredLoginItem: Bool { didSet { defaults.set(registeredLoginItem, forKey: Key.registeredLoginItem) } }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        skippedApps = Set(defaults.stringArray(forKey: Key.skippedApps) ?? [])
        lastRefresh = defaults.object(forKey: Key.lastRefresh) as? Date
        registeredLoginItem = defaults.bool(forKey: Key.registeredLoginItem)
    }
}
