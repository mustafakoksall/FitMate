import Foundation

// Domain layer: pure Swift. The profile's values and the checks on what the
// user types for them (FR-SE-4). Heights are always centimetres here.

/// The single user profile as plain values (FR-SE-4). Every field is optional
/// until the user fills it in.
nonisolated struct ProfileValues: Equatable, Sendable {
    var heightCm: Double?
    var birthDate: Date?
    var sex: Sex?
}

nonisolated enum ProfileRules {
    /// Heights outside this range are typing mistakes (the tallest person on
    /// record was 272 cm).
    static let heightRangeCm: ClosedRange<Double> = 50...272

    /// The earliest birth date the date picker offers.
    static let earliestBirthDate = Date(timeIntervalSince1970: -2_208_988_800) // 1 Jan 1900, UTC

    enum HeightProblem: Error, Equatable, Sendable {
        case notNumber
        case outOfRange
    }

    /// A height typed in centimetres. Empty means "no height" (nil).
    static func height(centimetresText: String) -> Result<Double?, HeightProblem> {
        let text = centimetresText.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return .success(nil) }
        guard let cm = NumberInput.decimal(text) else { return .failure(.notNumber) }
        return checked(cm)
    }

    /// A height typed as feet and inches (imperial). Both empty means "no height".
    /// Feet must be whole; inches may have a decimal and must be below 12.
    static func height(feetText: String, inchesText: String) -> Result<Double?, HeightProblem> {
        let feetPart = feetText.trimmingCharacters(in: .whitespaces)
        let inchesPart = inchesText.trimmingCharacters(in: .whitespaces)
        if feetPart.isEmpty && inchesPart.isEmpty { return .success(nil) }
        guard let feet = NumberInput.wholeNumberOrZero(feetPart), feet >= 0 else { return .failure(.notNumber) }
        let inches: Double
        if inchesPart.isEmpty {
            inches = 0
        } else {
            guard let value = NumberInput.decimal(inchesPart), value >= 0, value < 12 else {
                return .failure(.notNumber)
            }
            inches = value
        }
        return checked(FeetAndInches(feet: feet, inches: inches).centimetres)
    }

    private static func checked(_ cm: Double) -> Result<Double?, HeightProblem> {
        heightRangeCm.contains(cm) ? .success(cm) : .failure(.outOfRange)
    }

    /// Birth dates from 1900 up to today.
    static func birthDateRange(now: Date) -> ClosedRange<Date> {
        earliestBirthDate...now
    }
}
