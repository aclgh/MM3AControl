import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L10n.tr("language.system")
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

final class L10n: ObservableObject, @unchecked Sendable {
    static let shared = L10n()

    @Published private(set) var language: AppLanguage = .system
    @Published private(set) var revision: Int = 0

    private let lock = NSLock()
    private var activeBundle: Bundle
    private var activeLocale: Locale

    private init() {
        let initial = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .system
        self.language = initial
        let resolved = Self.resolveBundleAndLocale(for: initial)
        self.activeBundle = resolved.bundle
        self.activeLocale = resolved.locale
    }

    @MainActor
    func setLanguage(_ language: AppLanguage) {
        let resolved = Self.resolveBundleAndLocale(for: language)
        lock.lock()
        self.activeBundle = resolved.bundle
        self.activeLocale = resolved.locale
        lock.unlock()

        self.language = language
        self.revision &+= 1
    }

    static func tr(_ key: String) -> String {
        shared.localizedString(for: key)
    }

    static func tr(_ key: String, _ args: CVarArg...) -> String {
        let format = shared.localizedString(for: key)
        let locale = shared.currentLocale()
        return String(format: format, locale: locale, arguments: args)
    }

    private func localizedString(for key: String) -> String {
        lock.lock()
        let bundle = activeBundle
        lock.unlock()
        return bundle.localizedString(forKey: key, value: nil, table: nil)
    }

    private func currentLocale() -> Locale {
        lock.lock()
        let locale = activeLocale
        lock.unlock()
        return locale
    }

    private static func resolveBundleAndLocale(for language: AppLanguage) -> (bundle: Bundle, locale: Locale) {
        let code: String
        switch language {
        case .system:
            let preferred = Bundle.preferredLocalizations(from: ["en", "zh-Hans"]).first ?? "en"
            code = preferred.hasPrefix("zh") ? "zh-Hans" : "en"
        case .zhHans:
            code = "zh-Hans"
        case .en:
            code = "en"
        }

        if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return (bundle, Locale(identifier: code))
        }
        return (Bundle.main, Locale(identifier: code))
    }
}
