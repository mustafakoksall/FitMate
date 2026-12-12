// Domain layer: pure Swift. The app-wide choices made in Settings
// (FR-SE-1 to FR-SE-3). `UnitSystem` lives in Workout/DisplayUnits.swift.

/// FR-SE-2: the language of the app, chosen inside the app. It may differ
/// from the device's own language.
nonisolated enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case english = "en"
    case turkish = "tr"

    /// The first supported language in a list such as `["tr-TR", "en-US"]`
    /// (the device's preferred languages), or English if none is supported.
    static func preferred(from identifiers: [String]) -> AppLanguage {
        for identifier in identifiers {
            let code = identifier
                .split(whereSeparator: { $0 == "-" || $0 == "_" })
                .first
                .map { $0.lowercased() }
            if let code, let language = AppLanguage(rawValue: code) {
                return language
            }
        }
        return .english
    }
}

/// FR-SE-3 and A-4: light or dark, with no "follow system" option.
nonisolated enum AppTheme: String, CaseIterable, Codable, Sendable {
    case light
    case dark
}
