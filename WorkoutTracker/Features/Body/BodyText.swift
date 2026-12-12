import SwiftUI

// Localized names and formatted values for the Body section (NFR-6). The
// strings live in Localizable.xcstrings, in English and Turkish.

extension MeasurementField {
    var label: LocalizedStringResource {
        switch self {
        case .weight: "Weight"
        case .height: "Height"
        case .neck: "Neck"
        case .shoulders: "Shoulders"
        case .chest: "Chest"
        case .waist: "Waist"
        case .hips: "Hips"
        case .leftArm: "Left arm"
        case .rightArm: "Right arm"
        case .leftForearm: "Left forearm"
        case .rightForearm: "Right forearm"
        case .leftThigh: "Left leg (thigh)"
        case .rightThigh: "Right leg (thigh)"
        case .leftCalf: "Left calf"
        case .rightCalf: "Right calf"
        }
    }
}

extension MeasurementLimb {
    var label: LocalizedStringResource {
        switch self {
        case .arm: "Arm"
        case .forearm: "Forearm"
        case .thigh: "Leg (thigh)"
        case .calf: "Calf"
        }
    }
}

extension BodyFatInput {
    var label: LocalizedStringResource {
        switch self {
        case .height: "Height"
        case .neck: "Neck"
        case .waist: "Waist"
        case .hips: "Hips"
        }
    }
}

extension UnitText {
    /// A circumference: "84.5 cm" or "33.3 in" (section 6.5: to 0.1).
    static func circumference(cm: Double, _ system: UnitSystem, locale: Locale) -> String {
        let value = tenths(DisplayUnits.displayLength(cm: cm, DisplayUnits.lengthUnit(system)), locale: locale)
        switch DisplayUnits.lengthUnit(system) {
        case .centimetres: return String(localized: "\(value) cm", in: locale)
        case .inches: return String(localized: "\(value) in", in: locale)
        }
    }

    /// One stored measurement value in the user's units.
    static func measurement(_ value: Double, _ field: MeasurementField, _ system: UnitSystem, locale: Locale) -> String {
        switch field.kind {
        case .weight: weight(kg: value, system, locale: locale)
        case .height: height(cm: value, system, locale: locale)
        case .circumference: circumference(cm: value, system, locale: locale)
        }
    }

    /// Body fat, e.g. "16.1%" or, in Turkish, "%16,1".
    static func bodyFat(_ percent: Double, locale: Locale) -> String {
        (percent / 100).formatted(.percent.precision(.fractionLength(1)).locale(locale))
    }
}

enum BodyText {
    /// Field names joined as a list in the app's language: "neck and height".
    static func list(_ inputs: Set<BodyFatInput>, locale: Locale) -> String {
        BodyFatInput.allCases
            .filter(inputs.contains)
            .map { String(localized: $0.label, in: locale) }
            .formatted(.list(type: .and).locale(locale))
    }

    /// A short line for a record in a list: its first few values.
    static func summary(_ record: MeasurementValues, _ system: UnitSystem, locale: Locale) -> String {
        let fields = record.filledFields
        let shown = fields.prefix(3).compactMap { field -> String? in
            guard let value = record[field] else { return nil }
            return "\(String(localized: field.label, in: locale)) \(UnitText.measurement(value, field, system, locale: locale))"
        }
        var text = shown.joined(separator: " · ")
        if fields.count > 3 {
            text += " " + String(localized: "+\(fields.count - 3) more", in: locale)
        }
        return text
    }
}
