import Foundation
import Observation

/// Languages the interface can be displayed in. English source text is the key for every
/// lookup, so English needs no table and missing translations always fall back to English.
enum AppLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    /// Picks the best supported language from an ordered preference list.
    /// Traditional Chinese variants are skipped until a Traditional table ships.
    static func resolve(preferredLanguages: [String]) -> AppLanguage {
        for tag in preferredLanguages {
            let subtags = tag.lowercased().replacingOccurrences(of: "_", with: "-").split(separator: "-")
            guard let code = subtags.first else { continue }
            switch code {
            case "en":
                return .english
            case "zh":
                let details = subtags.dropFirst()
                if details.contains(where: { $0 == "hant" || $0 == "tw" || $0 == "hk" || $0 == "mo" }) { continue }
                return .simplifiedChinese
            default:
                continue
            }
        }
        return .english
    }
}

/// The stored language preference. `system` follows the macOS preferred-language order.
enum LanguageMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    var id: String { rawValue }
}

/// Owns the language preference and translation tables. Views that call ``L(_:)`` during
/// body evaluation are refreshed automatically when ``select(_:)`` changes the language.
@MainActor
@Observable
final class Localization {
    static let shared = Localization()
    static let defaultsKey = "language"

    private let defaults: UserDefaults
    private let preferredLanguages: () -> [String]
    private let tables: [AppLanguage: [String: String]]
    private(set) var mode: LanguageMode

    init(defaults: UserDefaults = .standard,
         preferredLanguages: @escaping () -> [String] = { Locale.preferredLanguages },
         tables: [AppLanguage: [String: String]] = [.simplifiedChinese: SimplifiedChineseStrings.table]) {
        self.defaults = defaults
        self.preferredLanguages = preferredLanguages
        self.tables = tables
        self.mode = LanguageMode(rawValue: defaults.string(forKey: Self.defaultsKey) ?? "") ?? .system
    }

    var language: AppLanguage {
        switch mode {
        case .system: AppLanguage.resolve(preferredLanguages: preferredLanguages())
        case .english: .english
        case .simplifiedChinese: .simplifiedChinese
        }
    }

    /// Stores a new preference. Switching updates visible text immediately; no relaunch is needed.
    func select(_ mode: LanguageMode) {
        self.mode = mode
        defaults.set(mode.rawValue, forKey: Self.defaultsKey)
    }

    /// Looks up an English source key in the active language. Missing entries fall back to the key.
    func text(_ key: String) -> String {
        tables[language]?[key] ?? key
    }

    func text(_ key: String, _ arguments: [CVarArg]) -> String {
        let pattern = text(key)
        return arguments.isEmpty ? pattern : String(format: pattern, locale: Locale.current, arguments: arguments)
    }
}

/// Translates an English source string into the active interface language.
@MainActor
func L(_ key: String) -> String { Localization.shared.text(key) }

/// Translates a format pattern, then substitutes arguments.
@MainActor
func L(_ key: String, _ arguments: CVarArg...) -> String {
    Localization.shared.text(key, arguments)
}

extension LanguageMode {
    /// Native language names stay in their own language so they remain recognizable.
    @MainActor var title: String {
        switch self {
        case .system: L("Follow System")
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        }
    }
}
