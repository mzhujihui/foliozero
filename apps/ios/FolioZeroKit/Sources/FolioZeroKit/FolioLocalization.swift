import Foundation

/// Centralized, Apple-standard `.lproj/Localizable.strings` localization gateway for FolioZeroKit.
/// - Reads directly from `Bundle.module`'s compiled `zh-Hans.lproj` and `en.lproj` tables.
/// - Automatically honors iOS system language and `-AppleLanguages "(en)"` / `"(zh-Hans)"` launch arguments.
/// - Supports concurrency-safe `@TaskLocal` language overrides for deterministic bilingual unit tests.
public enum FolioL10n {
    public enum Language: String, CaseIterable, Sendable {
        case zhHans = "zh-Hans"
        case en = "en"

        public var localeIdentifier: String {
            switch self {
            case .zhHans: return "zh_Hans_CN"
            case .en: return "en_US"
            }
        }
    }

    @TaskLocal
    public static var languageOverride: Language?

    private static let cachedEnBundle: Bundle? = {
        guard let path = Bundle.module.path(forResource: Language.en.rawValue, ofType: "lproj") else {
            return nil
        }
        return Bundle(path: path)
    }()

    private static let cachedZhHansBundle: Bundle? = {
        guard let path = Bundle.module.path(forResource: Language.zhHans.rawValue, ofType: "lproj") else {
            return nil
        }
        return Bundle(path: path)
    }()

    /// Resolves the active UI language from `@TaskLocal` override or `Locale.preferredLanguages`.
    /// Non-Chinese global locales gracefully default to English (`en`).
    public static func currentLanguage() -> Language {
        if let languageOverride {
            return languageOverride
        }
        let preferred = Bundle.preferredLocalizations(
            from: [Language.en.rawValue, Language.zhHans.rawValue],
            forPreferences: Locale.preferredLanguages
        )
        if let first = preferred.first, first.lowercased().hasPrefix("zh") {
            return .zhHans
        }
        return .en
    }

    public static var isEnglish: Bool {
        currentLanguage() == .en
    }

    public static var currentLocale: Locale {
        Locale(identifier: currentLanguage().localeIdentifier)
    }

    /// Runs a synchronous block with an explicit localization language override (for bilingual testing).
    @discardableResult
    public static func withLanguage<T>(_ language: Language, operation: () throws -> T) rethrows -> T {
        try $languageOverride.withValue(language, operation: operation)
    }

    /// Runs an asynchronous block with an explicit localization language override (for bilingual testing).
    @discardableResult
    public static func withLanguage<T>(_ language: Language, operation: () async throws -> T) async rethrows -> T {
        try await $languageOverride.withValue(language, operation: operation)
    }

    /// Returns the `.lproj` bundle inside `Bundle.module` for the requested language.
    public static func bundle(for language: Language) -> Bundle? {
        switch language {
        case .en: return cachedEnBundle
        case .zhHans: return cachedZhHansBundle
        }
    }

    /// Looks up a localized string by key from `Bundle.module`'s `Localizable.strings`.
    public static func string(_ key: String, language: Language? = nil) -> String {
        let resolved = language ?? currentLanguage()
        let sentinel = "__FZ_MISSING_KEY__"
        if let langBundle = bundle(for: resolved) {
            let value = langBundle.localizedString(forKey: key, value: sentinel, table: "Localizable")
            if value != sentinel {
                return value
            }
        }
        let fallback = Bundle.module.localizedString(forKey: key, value: sentinel, table: "Localizable")
        return fallback == sentinel ? key : fallback
    }

    /// Looks up a localized format string and formats it with the active language's `Locale`.
    public static func format(_ key: String, language: Language? = nil, _ arguments: CVarArg...) -> String {
        let resolved = language ?? currentLanguage()
        let template = string(key, language: resolved)
        return String(format: template, locale: Locale(identifier: resolved.localeIdentifier), arguments: arguments)
    }

    /// Loads the complete `.strings` dictionary for a language (used by bilingual gate tests).
    public static func allEntries(for language: Language) -> [String: String] {
        guard let url = Bundle.module.url(
            forResource: "Localizable",
            withExtension: "strings",
            subdirectory: "\(language.rawValue).lproj"
        ) ?? bundle(for: language)?.url(forResource: "Localizable", withExtension: "strings"),
            let dict = NSDictionary(contentsOf: url) as? [String: String]
        else {
            return [:]
        }
        return dict
    }

    /// Formats a month-day label naturally for the active language (e.g. `10月14日` / `Oct 14`).
    public static func monthDay(month: Int, day: Int, language: Language? = nil) -> String {
        let resolved = language ?? currentLanguage()
        switch resolved {
        case .zhHans:
            return "\(month)月\(day)日"
        case .en:
            let months = ["", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            let m = (month >= 1 && month < months.count) ? months[month] : "\(month)"
            return "\(m) \(day)"
        }
    }

    /// Returns a weekday label for Gregorian `1...7` (`1 = Sun`, `7 = Sat`).
    public static func weekday(_ weekday: Int, language: Language? = nil) -> String? {
        let resolved = language ?? currentLanguage()
        switch resolved {
        case .zhHans:
            let names = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            return (weekday >= 1 && weekday < names.count) ? names[weekday] : nil
        case .en:
            let names = ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            return (weekday >= 1 && weekday < names.count) ? names[weekday] : nil
        }
    }
}

@inline(__always)
internal func fzL(_ key: String) -> String {
    FolioL10n.string(key)
}

@inline(__always)
internal func fzL(_ key: String, _ arguments: CVarArg...) -> String {
    let resolved = FolioL10n.currentLanguage()
    let template = FolioL10n.string(key, language: resolved)
    return String(format: template, locale: Locale(identifier: resolved.localeIdentifier), arguments: arguments)
}
