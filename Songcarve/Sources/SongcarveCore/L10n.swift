import Foundation

// MARK: - Languages

public enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case en
    case es
    case de
    case fr
    case it
    case zh

    public var id: String { rawValue }

    /// Name of the language written in that language.
    public var nativeName: String {
        switch self {
        case .en: return "English"
        case .es: return "Español"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .it: return "Italiano"
        case .zh: return "简体中文"
        }
    }

    public var flag: String {
        switch self {
        case .en: return "🇬🇧"
        case .es: return "🇪🇸"
        case .de: return "🇩🇪"
        case .fr: return "🇫🇷"
        case .it: return "🇮🇹"
        case .zh: return "🇨🇳"
        }
    }

    /// Best supported language for the current system locale, English otherwise.
    public static var systemDefault: AppLanguage {
        guard let preferred = Locale.preferredLanguages.first?.lowercased() else { return .en }
        if preferred.hasPrefix("es") { return .es }
        if preferred.hasPrefix("de") { return .de }
        if preferred.hasPrefix("fr") { return .fr }
        if preferred.hasPrefix("it") { return .it }
        if preferred.hasPrefix("zh") { return .zh }
        return .en
    }
}

// MARK: - Localization helper

/// Lightweight runtime localization. Spanish strings are used as keys; every other language comes from `Translations`.
public enum L10n {
    public static let defaultsKey = "songcarve.language"

    public static var language: AppLanguage {
        if let raw = UserDefaults.standard.string(forKey: defaultsKey), let lang = AppLanguage(rawValue: raw) {
            return lang
        }
        return .systemDefault
    }

    public static func setLanguage(_ language: AppLanguage) {
        UserDefaults.standard.set(language.rawValue, forKey: defaultsKey)
    }

    public static func t(_ key: String) -> String {
        let lang = language
        if lang == .es { return key }
        if let value = Translations.all[lang]?[key], !value.isEmpty { return value }
        if let value = Translations.all[.en]?[key], !value.isEmpty { return value }
        return key
    }

    public static func t(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), locale: Locale(identifier: "en_US_POSIX"), arguments: args)
    }

    /// True when the key has a translation in every supported language (used by the self-check).
    public static func missingKeys() -> [String: [String]] {
        var missing: [String: [String]] = [:]
        let keys = Set(Translations.all[.en]?.keys.map { $0 } ?? [])
        for lang in AppLanguage.allCases where lang != .es {
            let missingInLang = keys.filter { (Translations.all[lang]?[$0] ?? "").isEmpty }.sorted()
            if !missingInLang.isEmpty { missing[lang.rawValue] = missingInLang }
        }
        return missing
    }
}

/// Shorthands used across the app: T("key") and TF("format %d", value).
public func T(_ key: String) -> String { L10n.t(key) }

public func TF(_ key: String, _ args: CVarArg...) -> String {
    String(format: L10n.t(key), locale: Locale(identifier: "en_US_POSIX"), arguments: args)
}
