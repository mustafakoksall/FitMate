import SwiftUI

extension EnvironmentValues {
    /// The units the user sees and types. Metric until Settings offers the switch (FR-SE-1).
    @Entry var unitSystem: UnitSystem = .metric
}

/// Turns stored metric values into text in the user's units and language.
/// The numbers come from Domain/DisplayUnits; this only formats them (NFR-6:
/// Turkish gets a decimal comma from the locale).
enum UnitText {
    static func number(_ value: Double, fractionDigits: Int = 1) -> String {
        // No grouping, so a value copied into a text field parses back exactly.
        value.formatted(.number.precision(.fractionLength(0...fractionDigits)).grouping(.never))
    }

    // MARK: Weight

    static func weightSymbol(_ system: UnitSystem) -> String {
        switch DisplayUnits.weightUnit(system) {
        case .kilograms: String(localized: "kg")
        case .pounds: String(localized: "lb")
        }
    }

    static func weight(kg: Double, _ system: UnitSystem) -> String {
        let value = number(UnitConversion.roundedToTenth(DisplayUnits.displayWeight(kg: kg, system)))
        switch DisplayUnits.weightUnit(system) {
        case .kilograms: return String(localized: "\(value) kg")
        case .pounds: return String(localized: "\(value) lb")
        }
    }

    /// FR-WL-6: "60 kg", or "BW + 10 kg (= 85 kg)", or "BW (= 75 kg)".
    static func load(_ load: SetLoad, _ system: UnitSystem) -> String {
        switch load {
        case .weight(let kg):
            return weight(kg: kg, system)
        case .bodyweight(let addedKg, let effectiveKg):
            let base = addedKg > 0
                ? String(localized: "BW + \(weight(kg: addedKg, system))")
                : String(localized: "BW")
            guard let effectiveKg else { return base }
            return String(localized: "\(base) (= \(weight(kg: effectiveKg, system)))")
        }
    }

    /// A set such as "8 × 60 kg".
    static func set(reps: Int, load: SetLoad, _ system: UnitSystem) -> String {
        String(localized: "\(reps) × \(self.load(load, system))")
    }

    // MARK: Cardio

    static func distanceSymbol(_ unit: DistanceUnit) -> String {
        switch unit {
        case .kilometres: String(localized: "km")
        case .miles: String(localized: "mi")
        case .metres: String(localized: "m")
        }
    }

    /// Metres are whole numbers; km and miles keep two decimals.
    static func distanceFractionDigits(_ unit: DistanceUnit) -> Int {
        unit == .metres ? 0 : 2
    }

    static func elevationSymbol(_ unit: ElevationUnit) -> String {
        switch unit {
        case .metres: String(localized: "m")
        case .feet: String(localized: "ft")
        }
    }

    /// FR-CA-4: "min/km", "min/100 m", "km/h" and the imperial forms.
    static func paceSymbol(_ style: PaceStyle) -> String {
        switch style {
        case .perKilometre: String(localized: "min/km")
        case .perMile: String(localized: "min/mi")
        case .per100Metres: String(localized: "min/100 m")
        case .kilometresPerHour: String(localized: "km/h")
        case .milesPerHour: String(localized: "mph")
        }
    }

    /// A stored pace in the activity's style, e.g. "5:46 min/km" or "28.5 km/h".
    static func pace(secondsPerKm: Double, _ style: PaceStyle) -> String? {
        guard let value = DisplayUnits.displayPace(secondsPerKm: secondsPerKm, style) else { return nil }
        let text = style.isSpeed
            ? number(value)
            : DurationParts(totalSeconds: value.rounded()).minutesSecondsText
        return "\(text) \(paceSymbol(style))"
    }
}
