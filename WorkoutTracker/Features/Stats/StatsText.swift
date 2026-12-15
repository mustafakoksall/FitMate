import Foundation

// Localized names and axis text for the Stats section (NFR-6). The strings
// live in Localizable.xcstrings, in English and Turkish.

extension StatsStore.Topic {
    var label: LocalizedStringResource {
        switch self {
        case .strength: "Strength"
        case .cardio: "Cardio"
        case .body: "Body"
        }
    }
}

extension StatsRange {
    var label: LocalizedStringResource {
        switch self {
        case .oneMonth: "1 month"
        case .threeMonths: "3 months"
        case .oneYear: "1 year"
        case .allTime: "All time"
        }
    }
}

extension BodyMetric {
    var label: LocalizedStringResource {
        switch self {
        case .measured(let field): field.label
        case .bodyFat: "Body fat"
        }
    }
}

extension BodyMetric {
    /// The number to plot, in the user's units (heights in inches for imperial).
    func display(_ value: Double, _ system: UnitSystem) -> Double {
        switch self {
        case .measured(let field): MeasurementUnits.display(value, field, system)
        case .bodyFat: value
        }
    }

    /// A stored value as text with its unit.
    func text(_ value: Double, _ system: UnitSystem, locale: Locale) -> String {
        switch self {
        case .measured(let field): UnitText.measurement(value, field, system, locale: locale)
        case .bodyFat: UnitText.bodyFat(value, locale: locale)
        }
    }
}
