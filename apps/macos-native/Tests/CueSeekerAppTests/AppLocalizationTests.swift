import Combine
import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct AppLocalizationTests {
    @Test
    func eachLanguageResolvesItsOwnLocalizationBundle() {
        let expectedTitles: [AppLanguage: String] = [
            .english: "Language",
            .simplifiedChinese: "语言",
            .traditionalChinese: "語言"
        ]

        for (language, expectedTitle) in expectedTitles {
            let bundle = AppLocalization._bundleForTesting(language)
            #expect(
                bundle.localizedString(
                    forKey: "settings.category.language",
                    value: "",
                    table: nil
                ) == expectedTitle
            )
        }
    }

    @Test
    func followSystemResolvesToABundledLocalization() {
        let bundle = AppLocalization._bundleForTesting(.followSystem)
        let title = bundle.localizedString(
            forKey: "settings.category.language",
            value: "",
            table: nil
        )
        #expect(["Language", "语言", "語言"].contains(title))
    }

    @MainActor
    @Test
    func changingTheLanguagePublishesOnlyOnTheLocalizationStore() {
        withTemporaryLocalizationUserDefaults { userDefaults in
            let settings = SettingsStore(userDefaults: userDefaults)
            var settingsUpdates = 0
            var localizationUpdates = 0
            let settingsSubscription = settings.objectWillChange.sink { _ in
                settingsUpdates += 1
            }
            let localizationSubscription = settings.localization.objectWillChange.sink { _ in
                localizationUpdates += 1
            }

            settings.localization.set(.simplifiedChinese)

            // Only the localization store invalidates, so a language switch cannot
            // re-render every surface that observes SettingsStore.
            #expect(localizationUpdates == 1)
            #expect(settingsUpdates == 0)
            #expect(settings.localization.language == .simplifiedChinese)
            #expect(userDefaults.string(forKey: "appLanguage") == "zh-Hans")
            #expect(L("settings.category.language") == "语言")

            settings.localization.set(.followSystem)
            settingsSubscription.cancel()
            localizationSubscription.cancel()
        }
    }

    @MainActor
    private func withTemporaryLocalizationUserDefaults(_ body: (UserDefaults) -> Void) {
        let suiteName = "CueSeekerLocalizationTests-\(UUID().uuidString)"
        let userDefaults = UserDefaults.temporary(suiteName: suiteName)!
        defer {
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        }

        body(userDefaults)
    }

    @Test
    func everyBundledLanguageDefinesTheSameKeys() {
        let english = localizableKeys(for: .english)

        #expect(!english.isEmpty)
        #expect(localizableKeys(for: .simplifiedChinese) == english)
        #expect(localizableKeys(for: .traditionalChinese) == english)
    }

    @Test
    func singularCountKeysDoNotContainUnresolvedFormatPlaceholders() {
        for language in [AppLanguage.english, .simplifiedChinese, .traditionalChinese] {
            let entries = localizableEntries(for: language)
            for (key, value) in entries where key.hasSuffix(".one") {
                #expect(!value.contains("%d"), "Key \(key) in \(language) should not contain %d: \(value)")
            }
        }
    }

    @MainActor
    @Test
    func hdrScreenshotSettingLocalizationAndPersistence() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)
        #expect(en["settings.appearance.hdr_screenshot"] == "HDR Screenshot")
        #expect(zhHans["settings.appearance.hdr_screenshot"] == "HDR 截图")
        #expect(zhHant["settings.appearance.hdr_screenshot"] == "HDR 截圖")

        withTemporaryLocalizationUserDefaults { userDefaults in
            let settings = SettingsStore(userDefaults: userDefaults)
            #expect(settings.hdrScreenshotEnabled == true)

            settings.hdrScreenshotEnabled = false
            #expect(userDefaults.bool(forKey: SettingsStore.hdrScreenshotEnabledKey) == false)

            let reloaded = SettingsStore(userDefaults: userDefaults)
            #expect(reloaded.hdrScreenshotEnabled == false)

            reloaded.hdrScreenshotEnabled = true
            #expect(userDefaults.bool(forKey: SettingsStore.hdrScreenshotEnabledKey) == true)
        }
    }

    /// Reads the keys a language actually ships, so a translation that is added to
    /// one language but forgotten in another fails the build instead of silently
    /// falling back to the key name at runtime.
    private func localizableKeys(for language: AppLanguage) -> Set<String> {
        Set(localizableEntries(for: language).keys)
    }

    private func localizableEntries(for language: AppLanguage) -> [String: String] {
        let bundle = AppLocalization._bundleForTesting(language)
        guard let path = bundle.path(forResource: "Localizable", ofType: "strings"),
              let entries = NSDictionary(contentsOfFile: path) as? [String: String]
        else {
            return [:]
        }
        return entries
    }
}

/// The focus overlay renders localized copy, so hosting it outside the App
/// shell still needs a language store in the environment.
@MainActor
func makeTestAppLocalizationStore() -> AppLocalizationStore {
    AppLocalizationStore(
        language: .followSystem,
        userDefaults: ApplicationPersistence.sharedUserDefaults(),
        userDefaultsKey: "appLanguage"
    )
}
