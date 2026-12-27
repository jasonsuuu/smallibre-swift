import XCTest
@testable import SmallibreApp

@MainActor final class LocalizationTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "SmallibreLocalizationTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testSystemLanguageResolvesSupportedPreferencesInOrder() {
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-Hans-CN", "en-US"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh_CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["fr-FR", "zh-Hans"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["en-GB", "zh-Hans"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-Hant-TW", "en-US"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-TW"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["de-DE"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: []), .english)
    }

    func testExplicitModeOverridesSystemAndPersists() {
        let defaults = makeDefaults()
        var system = ["zh-Hans-CN"]
        let localization = Localization(defaults: defaults, preferredLanguages: { system })
        XCTAssertEqual(localization.mode, .system)
        XCTAssertEqual(localization.language, .simplifiedChinese)
        XCTAssertEqual(localization.text("Settings"), "设置")

        localization.select(.english)
        XCTAssertEqual(localization.language, .english)
        XCTAssertEqual(localization.text("Settings"), "Settings")

        system = ["en-US"]
        let reloaded = Localization(defaults: defaults, preferredLanguages: { ["zh-Hans-CN"] })
        XCTAssertEqual(reloaded.mode, .english)
        XCTAssertEqual(reloaded.language, .english)
        XCTAssertEqual(reloaded.text("Settings"), "Settings")

        reloaded.select(.system)
        XCTAssertEqual(reloaded.mode, .system)
        XCTAssertEqual(reloaded.language, .simplifiedChinese)
        XCTAssertEqual(reloaded.text("Settings"), "设置")
    }

    func testMissingTranslationsFallBackToEnglishKey() {
        let localization = Localization(defaults: makeDefaults(), preferredLanguages: { ["zh-Hans"] })
        XCTAssertEqual(localization.text("A phrase with no translation yet"), "A phrase with no translation yet")
        XCTAssertEqual(localization.text("Add Books"), "添加图书")
    }

    func testFormattingUsesTranslatedPattern() {
        let localization = Localization(defaults: makeDefaults(), preferredLanguages: { ["zh-Hans"] },
                                        tables: [.simplifiedChinese: ["%d books": "共 %d 本书"]])
        XCTAssertEqual(localization.text("%d books", [3]), "共 3 本书")
        XCTAssertEqual(localization.text("%d books", []), "共 %d 本书")
    }

    func testChineseTableCoversSettingsAndCoreNavigation() {
        let table = SimplifiedChineseStrings.table
        for key in ["Settings", "Language", "Appearance", "Follow System", "System", "Light", "Dark", "Done", "Library",
                    "All Books", "Personalized", "Unread", "Read", "Formats", "Saved views", "Device", "Add Books", "OK", "Cancel",
                    "AI Fill", "Fill Empty Fields", "Replace All Fields", "AI Fill settings", "API URL", "Model", "API key",
                    "Delete book…", "Delete selected books…", "Deleting book…", "Deleting %d books…"] {
            XCTAssertNotNil(table[key], "Missing translation for \(key)")
            XCTAssertFalse(table[key]?.isEmpty ?? true, "Empty translation for \(key)")
        }
    }
}
