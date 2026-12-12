import SwiftUI

extension EnvironmentValues {
    /// The units the user sees and types, set from Settings (FR-SE-1).
    @Entry var unitSystem: UnitSystem = .metric
}

/// Turns stored metric values into text in the user's units and language.
/// The numbers come from Domain/DisplayUnits; this only formats them. The
/// locale is the app's language from Settings (NFR-6: Turkish gets a decimal
/// comma), so views pass `@Environment(\.locale)`.
enum UnitText {
    static func number(_ value: Double, fractionDigits: Int = 1, locale: Locale) -> String {
        // No grouping, so a value copied into a text field parses back exactly.
        value.formatted(.number.precision(.fractionLength(0...fractionDigits)).grouping(.never).locale(locale))
    }

    /// Section 6.5: weights and circumferences are shown rounded to 0.1.
    static func tenths(_ value: Double, locale: Locale) -> String {
        number(UnitConversion.roundedToTenth(value), fractionDigits: 1, locale: locale)
    }

    // MARK: Weight

    static func weightSymbol(_ system: UnitSystem, locale: Locale) -> String {
        switch DisplayUnits.weightUnit(system) {
        case .kilograms: String(localized: "kg", in: locale)
        case .pounds: String(localized: "lb", in: locale)
        }
    }

    /// A stored weight as the number to put in a text field, rounded to 0.1.
    static func weightNumber(kg: Double, _ system: UnitSystem, locale: Locale) -> String {
        tenths(DisplayUnits.displayWeight(kg: kg, system), locale: locale)
    }

    static func weight(kg: Double, _ system: UnitSystem, locale: Locale) -> String {
        let value = weightNumber(kg: kg, system, locale: locale)
        switch DisplayUnits.weightUnit(system) {
        case .kilograms: return String(localized: "\(value) kg", in: locale)
        case .pounds: return String(localized: "\(value) lb", in: locale)
        }
    }

    /// FR-WL-6: "60 kg", or "BW + 10 kg (= 85 kg)", or "BW (= 75 kg)".
    static func load(_ load: SetLoad, _ system: UnitSystem, locale: Locale) -> String {
        switch load {
        case .weight(let kg):
            return weight(kg: kg, system, locale: locale)
        case .bodyweight(let addedKg, let effectiveKg):
            let base = addedKg > 0
                ? String(localized: "BW + \(weight(kg: addedKg, system, locale: locale))", in: locale)
                : String(localized: "BW", in: locale)
            guard let effectiveKg else { return base }
            return String(localized: "\(base) (= \(weight(kg: effectiveKg, system, locale: locale)))", in: locale)
        }
    }

    /// A set such as "8 × 60 kg".
    static func set(reps: Int, load: SetLoad, _ system: UnitSystem, locale: Locale) -> String {
        String(localized: "\(reps) × \(self.load(load, system, locale: locale))", in: locale)
    }

    // MARK: Length (height, circumferences)

    static func lengthSymbol(_ unit: LengthUnit, locale: Locale) -> String {
        switch unit {
        case .centimetres: String(localized: "cm", in: locale)
        case .inches: String(localized: "in", in: locale)
        }
    }

    /// A height: "178.4 cm", or "5 ft 10.2 in" in imperial (section 6.5: to 0.1).
    static func height(cm: Double, _ system: UnitSystem, locale: Locale) -> String {
        switch system {
        case .metric:
            let value = tenths(cm, locale: locale)
            return String(localized: "\(value) cm", in: locale)
        case .imperial:
            let parts = FeetAndInches(centimetres: cm)
            let inches = tenths(parts.inches, locale: locale)
            return String(localized: "\(parts.feet) ft \(inches) in", in: locale)
        }
    }

    // MARK: Cardio

    static func distanceSymbol(_ unit: DistanceUnit, locale: Locale) -> String {
        switch unit {
        case .kilometres: String(localized: "km", in: locale)
        case .miles: String(localized: "mi", in: locale)
        case .metres: String(localized: "m", in: locale)
        }
    }

    /// Metres are whole numbers; km and miles keep two decimals.
    static func distanceFractionDigits(_ unit: DistanceUnit) -> Int {
        unit == .metres ? 0 : 2
    }

    static func elevationSymbol(_ unit: ElevationUnit, locale: Locale) -> String {
        switch unit {
        case .metres: String(localized: "m", in: locale)
        case .feet: String(localized: "ft", in: locale)
        }
    }

    /// FR-CA-4: "min/km", "min/100 m", "km/h" and the imperial forms.
    static func paceSymbol(_ style: PaceStyle, locale: Locale) -> String {
        switch style {
        case .perKilometre: String(localized: "min/km", in: locale)
        case .perMile: String(localized: "min/mi", in: locale)
        case .per100Metres: String(localized: "min/100 m", in: locale)
        case .kilometresPerHour: String(localized: "km/h", in: locale)
        case .milesPerHour: String(localized: "mph", in: locale)
        }
    }

    /// A stored pace in the activity's style, e.g. "5:46 min/km" or "28,5 km/h".
    static func pace(secondsPerKm: Double, _ style: PaceStyle, locale: Locale) -> String? {
        guard let value = DisplayUnits.displayPace(secondsPerKm: secondsPerKm, style) else { return nil }
        let text = style.isSpeed
            ? number(value, locale: locale)
            : DurationParts(totalSeconds: value.rounded()).minutesSecondsText
        return "\(text) \(paceSymbol(style, locale: locale))"
    }
}
