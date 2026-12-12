import Foundation
import Observation

/// Units, language and theme (FR-SE-1 to FR-SE-3), saved as soon as they change.
///
/// Kept in UserDefaults, not the database: they describe how this device shows
/// the data, like the last-backup date, so importing a backup made on another
/// device does not change them, and no schema version is needed.
@Observable
final class AppSettings {
    /// FR-SE-1: metric by default.
    var units: UnitSystem {
        didSet { defaults.set(units.rawValue, forKey: Keys.units) }
    }

    /// FR-SE-2. The screens follow it at once through the SwiftUI locale.
    var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: Keys.language)
            Self.applyToSystemText(language, defaults: defaults)
        }
    }

    /// FR-SE-3. Nil only until the first launch has copied the system's look.
    private(set) var theme: AppTheme?

    @ObservationIgnored private let defaults: UserDefaults

    enum Keys {
        static let units = "settings.units"
        static let language = "settings.language"
        static let theme = "settings.theme"
        /// Apple's own key for an app's language (the same one the iPhone's
        /// per-app language setting writes). Read once when the app starts.
        static let appleLanguages = "AppleLanguages"
    }

    /// `systemLanguages` is the device's preferred list, used only the first time.
    init(defaults: UserDefaults = .standard, systemLanguages: [String] = Locale.preferredLanguages) {
        self.defaults = defaults
        units = defaults.string(forKey: Keys.units).flatMap(UnitSystem.init(rawValue:)) ?? .metric
        language = defaults.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:))
            ?? AppLanguage.preferred(from: systemLanguages)
        theme = defaults.string(forKey: Keys.theme).flatMap(AppTheme.init(rawValue:))
    }

    /// The locale every screen formats and translates with: English or Turkish
    /// words, dates and decimal separators, whatever the device's language is.
    var locale: Locale { language.locale }

    func setTheme(_ theme: AppTheme) {
        self.theme = theme
        defaults.set(theme.rawValue, forKey: Keys.theme)
    }

    /// First launch: keep the look the device already uses, then it is a setting like any other.
    func adoptSystemThemeIfUnset(_ system: AppTheme) {
        if theme == nil { setTheme(system) }
    }

    /// Text drawn by the system rather than by the app (menus on Mac, file
    /// panels, some alerts) is chosen when the app starts. Writing Apple's key
    /// makes it match the chosen language from the next launch on.
    private static func applyToSystemText(_ language: AppLanguage, defaults: UserDefaults) {
        defaults.set([language.rawValue], forKey: Keys.appleLanguages)
    }
}

extension AppLanguage {
    var locale: Locale { Locale(identifier: rawValue) }
}

extension AppSettings {
    /// Settings kept in memory only, for previews.
    static var preview: AppSettings {
        AppSettings(defaults: UserDefaults(suiteName: "preview.settings") ?? .standard)
    }
}
