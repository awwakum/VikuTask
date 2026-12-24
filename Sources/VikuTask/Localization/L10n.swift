import Foundation

/// Supported UI language preferences.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case russian
    case english

    public var id: String { rawValue }
}

/// Runtime-switchable localization lookup reading `.lproj` string tables from the app or SwiftPM module bundle.
@MainActor
public enum L10n {
    public static var currentLanguage: AppLanguage = .system

    private static var cachedBundles: [String: Bundle] = [:]

    public static func string(_ key: String, comment: String = "") -> String {
        let langCode = resolvedLanguageCode()
        if let bundle = lprojBundle(for: langCode) {
            let localized = bundle.localizedString(forKey: key, value: nil, table: nil)
            if localized != key {
                return localized
            }
        }
        if langCode != "en", let fallback = lprojBundle(for: "en") {
            let localized = fallback.localizedString(forKey: key, value: nil, table: nil)
            if localized != key {
                return localized
            }
        }
        return key
    }

    public static func formatted(_ key: String, _ args: CVarArg...) -> String {
        let format = string(key)
        return String(format: format, locale: currentLocale(), arguments: args)
    }

    public static func currentLocale() -> Locale {
        switch currentLanguage {
        case .system: return .autoupdatingCurrent
        case .russian: return Locale(identifier: "ru")
        case .english: return Locale(identifier: "en")
        }
    }

    public static func taskCountSubtitle(_ count: Int) -> String {
        if resolvedLanguageCode() == "ru" {
            let mod100 = count % 100
            let mod10 = count % 10
            if mod100 >= 11 && mod100 <= 14 {
                return "\(count) задач"
            }
            switch mod10 {
            case 1: return "\(count) задача"
            case 2, 3, 4: return "\(count) задачи"
            default: return "\(count) задач"
            }
        }
        return count == 1 ? "1 task" : "\(count) tasks"
    }

    private static func resolvedLanguageCode() -> String {
        switch currentLanguage {
        case .russian:
            return "ru"
        case .english:
            return "en"
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("ru") ? "ru" : "en"
        }
    }

    private static func lprojBundle(for code: String) -> Bundle? {
        if let cached = cachedBundles[code] {
            return cached
        }

        let candidates: [URL?] = [
            Bundle.main.url(forResource: code, withExtension: "lproj"),
            Bundle.main.resourceURL?
                .appendingPathComponent("VikuTask_VikuTask.bundle")
                .appendingPathComponent("\(code).lproj"),
            Bundle.main.bundleURL
                .appendingPathComponent("VikuTask_VikuTask.bundle")
                .appendingPathComponent("\(code).lproj")
        ]

        for candidate in candidates.compactMap({ $0 }) {
            if let bundle = Bundle(url: candidate) {
                cachedBundles[code] = bundle
                return bundle
            }
        }

        // Fallback to SwiftPM Bundle.module only in unbundled `swift run` development mode.
        if Bundle.main.bundleURL.pathExtension != "app",
           let moduleURL = Bundle.module.url(forResource: code, withExtension: "lproj"),
           let bundle = Bundle(url: moduleURL) {
            cachedBundles[code] = bundle
            return bundle
        }

        return nil
    }
}
