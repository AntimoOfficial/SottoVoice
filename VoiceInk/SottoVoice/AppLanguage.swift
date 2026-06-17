import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    static let storageKey = "SottoVoiceAppLanguage"

    case system
    case english
    case simplifiedChinese

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system:
            return String(localized: "System Language")
        case .english:
            return String(localized: "English")
        case .simplifiedChinese:
            return String(localized: "Simplified Chinese")
        }
    }

    var locale: Locale? {
        switch self {
        case .system:
            return nil
        case .english:
            return Locale(identifier: "en")
        case .simplifiedChinese:
            return Locale(identifier: "zh-Hans")
        }
    }

    var appleLanguages: [String]? {
        switch self {
        case .system:
            return nil
        case .english:
            return ["en"]
        case .simplifiedChinese:
            return ["zh-Hans"]
        }
    }

    static func applyStoredLanguagePreference(defaults: UserDefaults = .standard) {
        let rawValue = defaults.string(forKey: storageKey) ?? AppLanguage.system.rawValue
        applyLanguagePreference(rawValue: rawValue, defaults: defaults)
    }

    static func applyLanguagePreference(rawValue: String, defaults: UserDefaults = .standard) {
        let language = AppLanguage(rawValue: rawValue) ?? .system

        if let appleLanguages = language.appleLanguages {
            defaults.set(appleLanguages, forKey: "AppleLanguages")
        } else {
            defaults.removeObject(forKey: "AppleLanguages")
        }

        defaults.synchronize()
    }
}
