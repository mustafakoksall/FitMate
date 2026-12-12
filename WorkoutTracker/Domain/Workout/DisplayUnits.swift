import Foundation

// Domain layer: pure Swift. Which unit a value is shown and typed in, and the
// conversion to and from the stored metric value (FR-SE-1, FR-CA-4, section 6.5).
// The user picks metric or imperial in Settings.

/// The units the user sees. Data is always stored in metric.
nonisolated enum UnitSystem: String, CaseIterable, Codable, Sendable {
    case metric
    case imperial
}

nonisolated enum WeightUnit: Sendable { case kilograms, pounds }
nonisolated enum DistanceUnit: Sendable { case kilometres, miles, metres }
nonisolated enum ElevationUnit: Sendable { case metres, feet }
/// Circumferences and height.
nonisolated enum LengthUnit: Sendable { case centimetres, inches }

/// A height in imperial units, e.g. 5 ft 10.9 in. Inches are rounded to 0.1
/// first and then split, so 5 ft 11.96 in becomes 6 ft 0 in, never 5 ft 12 in.
nonisolated struct FeetAndInches: Equatable, Sendable {
    var feet: Int
    var inches: Double

    init(feet: Int, inches: Double) {
        self.feet = feet
        self.inches = inches
    }

    init(centimetres: Double) {
        let totalInches = UnitConversion.roundedToTenth(UnitConversion.cmToInches(centimetres))
        let wholeFeet = Int((totalInches / 12).rounded(.down))
        feet = wholeFeet
        inches = UnitConversion.roundedToTenth(totalInches - Double(wholeFeet) * 12)
    }

    var centimetres: Double {
        UnitConversion.inchesToCm(Double(feet) * 12 + inches)
    }
}

/// FR-CA-4: how pace is shown for each activity.
nonisolated enum PaceStyle: Sendable {
    /// Time per kilometre (running, walking).
    case perKilometre
    /// Time per mile (running, walking in imperial).
    case perMile
    /// Time per 100 metres (swimming, D-4).
    case per100Metres
    /// Speed (cycling).
    case kilometresPerHour
    case milesPerHour

    /// Speeds are typed as one decimal number; the others as minutes and seconds.
    var isSpeed: Bool { self == .kilometresPerHour || self == .milesPerHour }
}

nonisolated enum DisplayUnits {
    // MARK: Weight

    static func weightUnit(_ system: UnitSystem) -> WeightUnit {
        system == .metric ? .kilograms : .pounds
    }

    static func displayWeight(kg: Double, _ system: UnitSystem) -> Double {
        system == .metric ? kg : UnitConversion.kgToLb(kg)
    }

    static func kilograms(fromDisplay value: Double, _ system: UnitSystem) -> Double {
        system == .metric ? value : UnitConversion.lbToKg(value)
    }

    // MARK: Distance

    /// Swimming is always in metres (D-4); other activities in km or miles.
    static func distanceUnit(_ activity: CardioActivity, _ system: UnitSystem) -> DistanceUnit {
        if activity == .swimming { return .metres }
        return system == .metric ? .kilometres : .miles
    }

    static func displayDistance(km: Double, _ unit: DistanceUnit) -> Double {
        switch unit {
        case .kilometres: km
        case .miles: UnitConversion.kmToMiles(km)
        case .metres: km * 1000
        }
    }

    static func kilometres(fromDisplay value: Double, _ unit: DistanceUnit) -> Double {
        switch unit {
        case .kilometres: value
        case .miles: UnitConversion.milesToKm(value)
        case .metres: value / 1000
        }
    }

    // MARK: Length (circumferences, height)

    static func lengthUnit(_ system: UnitSystem) -> LengthUnit {
        system == .metric ? .centimetres : .inches
    }

    static func displayLength(cm: Double, _ unit: LengthUnit) -> Double {
        unit == .centimetres ? cm : UnitConversion.cmToInches(cm)
    }

    static func centimetres(fromDisplay value: Double, _ unit: LengthUnit) -> Double {
        unit == .centimetres ? value : UnitConversion.inchesToCm(value)
    }

    // MARK: Elevation

    static func elevationUnit(_ system: UnitSystem) -> ElevationUnit {
        system == .metric ? .metres : .feet
    }

    static func displayElevation(metres: Double, _ unit: ElevationUnit) -> Double {
        unit == .metres ? metres : UnitConversion.metresToFeet(metres)
    }

    static func metres(fromDisplay value: Double, _ unit: ElevationUnit) -> Double {
        unit == .metres ? value : UnitConversion.feetToMetres(value)
    }

    // MARK: Pace

    static func paceStyle(_ activity: CardioActivity, _ system: UnitSystem) -> PaceStyle {
        switch activity {
        case .running, .walking: system == .metric ? .perKilometre : .perMile
        case .swimming: .per100Metres
        case .cycling: system == .metric ? .kilometresPerHour : .milesPerHour
        }
    }

    /// Seconds per unit distance for time styles; km/h or mph for speeds.
    /// Nil when a speed cannot be worked out (a pace of 0).
    static func displayPace(secondsPerKm: Double, _ style: PaceStyle) -> Double? {
        switch style {
        case .perKilometre: secondsPerKm
        case .perMile: UnitConversion.secondsPerKmToSecondsPerMile(secondsPerKm)
        case .per100Metres: UnitConversion.secondsPerKmToSecondsPer100m(secondsPerKm)
        case .kilometresPerHour: UnitConversion.secondsPerKmToKmPerHour(secondsPerKm)
        case .milesPerHour: UnitConversion.secondsPerKmToKmPerHour(secondsPerKm).map(UnitConversion.kmToMiles)
        }
    }

    /// The stored pace (seconds per km) from a typed value. Nil for a speed of 0.
    static func secondsPerKm(fromDisplay value: Double, _ style: PaceStyle) -> Double? {
        switch style {
        case .perKilometre: value
        case .perMile: UnitConversion.secondsPerMileToSecondsPerKm(value)
        case .per100Metres: UnitConversion.secondsPer100mToSecondsPerKm(value)
        case .kilometresPerHour: UnitConversion.kmPerHourToSecondsPerKm(value)
        case .milesPerHour: UnitConversion.kmPerHourToSecondsPerKm(UnitConversion.milesToKm(value))
        }
    }
}
