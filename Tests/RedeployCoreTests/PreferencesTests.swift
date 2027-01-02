import Foundation
import Testing
@testable import RedeployCore

@MainActor
@Suite(.serialized)
final class PreferencesTests {
    private nonisolated let suite = "redeploy-tests"
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    @Test func readsValuesSavedByEarlierVersions() {
        defaults.set(["hub", "hub@ipad"], forKey: "skippedApps")
        defaults.set(date("2027-01-02T09:46:28Z"), forKey: "lastRefresh")
        defaults.set(true, forKey: "registeredLoginItem")

        let preferences = Preferences(defaults: defaults)

        #expect(preferences.skippedApps == ["hub", "hub@ipad"])
        #expect(preferences.lastRefresh == date("2027-01-02T09:46:28Z"))
        #expect(preferences.registeredLoginItem)
    }

    @Test func usesDefaultsWithoutSavingThem() {
        let preferences = Preferences(defaults: defaults)

        #expect(preferences.skippedApps.isEmpty)
        #expect(preferences.lastRefresh == nil)
        #expect(!preferences.registeredLoginItem)
        #expect(UserDefaults.standard.persistentDomain(forName: suite) == nil)
    }

    @Test func changesAreSavedUnderTheSameKeysAndValues() {
        let preferences = Preferences(defaults: defaults)
        preferences.skippedApps.insert("wda")
        preferences.skippedApps.insert("fiido")
        preferences.lastRefresh = date("2027-01-02T09:46:28Z")
        preferences.registeredLoginItem = true

        #expect(defaults.stringArray(forKey: "skippedApps") == ["fiido", "wda"])
        #expect(defaults.object(forKey: "lastRefresh") as? Date == date("2027-01-02T09:46:28Z"))
        #expect(defaults.bool(forKey: "registeredLoginItem"))
    }
}
