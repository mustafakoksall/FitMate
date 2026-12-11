/// Section 6.5: data is stored in metric units and converted only for display.
/// The factors are exact by definition.
nonisolated enum UnitConversion {
    static let kgPerPound = 0.45359237
    static let kmPerMile = 1.609344
    static let cmPerInch = 2.54
    static let metresPerFoot = 0.3048

    // Weight
    static func kgToLb(_ kg: Double) -> Double { kg / kgPerPound }
    static func lbToKg(_ lb: Double) -> Double { lb * kgPerPound }

    // Distance
    static func kmToMiles(_ km: Double) -> Double { km / kmPerMile }
    static func milesToKm(_ miles: Double) -> Double { miles * kmPerMile }

    // Circumference and height
    static func cmToInches(_ cm: Double) -> Double { cm / cmPerInch }
    static func inchesToCm(_ inches: Double) -> Double { inches * cmPerInch }

    // Elevation
    static func metresToFeet(_ metres: Double) -> Double { metres / metresPerFoot }
    static func feetToMetres(_ feet: Double) -> Double { feet * metresPerFoot }

    // Pace is stored in seconds per km (FR-CA-4 display forms below).
    static func secondsPerKmToSecondsPerMile(_ s: Double) -> Double { s * kmPerMile }
    static func secondsPerMileToSecondsPerKm(_ s: Double) -> Double { s / kmPerMile }

    /// Swimming pace: seconds per 100 m.
    static func secondsPerKmToSecondsPer100m(_ s: Double) -> Double { s / 10 }
    static func secondsPer100mToSecondsPerKm(_ s: Double) -> Double { s * 10 }

    /// Cycling speed. Nil for a pace of 0 (no meaningful speed).
    static func secondsPerKmToKmPerHour(_ s: Double) -> Double? { s > 0 ? 3600 / s : nil }
    static func kmPerHourToSecondsPerKm(_ kmh: Double) -> Double? { kmh > 0 ? 3600 / kmh : nil }

    /// Rounds to one decimal place, as weights, circumferences and body fat are shown.
    static func roundedToTenth(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }
}
