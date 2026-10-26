import Foundation

/// UI language: Indonesian or English. By default it follows the macOS system language
/// (prefix "id" = Indonesian, anything else = English); it can be forced from the menu bar.
enum AppLanguage: String, CaseIterable {
    case auto, en, id
}

enum L10n {
    static let defaultsKey = "appLanguage"

    static var setting: AppLanguage {
        get { AppLanguage(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .auto }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    /// The language currently in effect (the setting combined with the system language).
    static var isIndonesian: Bool {
        switch setting {
        case .id:   return true
        case .en:   return false
        case .auto: return (Locale.preferredLanguages.first ?? "en").hasPrefix("id")
        }
    }

    /// Picks the text for the active language: `L10n.t("Selesai", "Done")`.
    static func t(_ id: String, _ en: String) -> String { isIndonesian ? id : en }

    static var locale: Locale { Locale(identifier: isIndonesian ? "id_ID" : "en_US") }

    /// Prefix of the error note (used to recognize notes that contain an error).
    static var errorPrefix: String { t("galat", "error") }
}
