import Foundation

// Domain layer: pure Swift. One body-metric record as plain values, and the
// checks on it (FR-BM-1, FR-BM-2). Everything is metric: kilograms and centimetres.

/// The values a measurement record can hold (FR-BM-1). Arm, forearm, leg
/// (thigh) and calf have separate left and right values (D-2).
nonisolated enum MeasurementField: String, CaseIterable, Hashable, Sendable {
    case weight, height
    case neck, shoulders, chest, waist, hips
    case leftArm, rightArm
    case leftForearm, rightForearm
    case leftThigh, rightThigh
    case leftCalf, rightCalf

    nonisolated enum Kind: Sendable {
        case weight
        case height
        /// A circumference in centimetres.
        case circumference
    }

    var kind: Kind {
        switch self {
        case .weight: .weight
        case .height: .height
        default: .circumference
        }
    }

    /// Neck, shoulders, chest, waist and hips: one value each.
    static let torso: [MeasurementField] = [.neck, .shoulders, .chest, .waist, .hips]
}

/// A limb measured on both sides (D-2).
nonisolated enum MeasurementLimb: String, CaseIterable, Hashable, Sendable {
    case arm, forearm, thigh, calf

    var left: MeasurementField {
        switch self {
        case .arm: .leftArm
        case .forearm: .leftForearm
        case .thigh: .leftThigh
        case .calf: .leftCalf
        }
    }

    var right: MeasurementField {
        switch self {
        case .arm: .rightArm
        case .forearm: .rightForearm
        case .thigh: .rightThigh
        case .calf: .rightCalf
        }
    }
}

/// One timestamped record. Any subset of the fields may be filled in (FR-BM-1),
/// and each record keeps its own date and time (FR-BM-2).
nonisolated struct MeasurementValues: Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var takenAt: Date
    var weightKg: Double?
    var heightCm: Double?
    var neckCm: Double?
    var shouldersCm: Double?
    var chestCm: Double?
    var waistCm: Double?
    var hipsCm: Double?
    var leftArmCm: Double?
    var rightArmCm: Double?
    var leftForearmCm: Double?
    var rightForearmCm: Double?
    var leftThighCm: Double?
    var rightThighCm: Double?
    var leftCalfCm: Double?
    var rightCalfCm: Double?

    init(id: UUID = UUID(), takenAt: Date) {
        self.id = id
        self.takenAt = takenAt
    }

    /// The value of one field, in kilograms (weight) or centimetres (the rest).
    subscript(field: MeasurementField) -> Double? {
        get {
            switch field {
            case .weight: weightKg
            case .height: heightCm
            case .neck: neckCm
            case .shoulders: shouldersCm
            case .chest: chestCm
            case .waist: waistCm
            case .hips: hipsCm
            case .leftArm: leftArmCm
            case .rightArm: rightArmCm
            case .leftForearm: leftForearmCm
            case .rightForearm: rightForearmCm
            case .leftThigh: leftThighCm
            case .rightThigh: rightThighCm
            case .leftCalf: leftCalfCm
            case .rightCalf: rightCalfCm
            }
        }
        set {
            switch field {
            case .weight: weightKg = newValue
            case .height: heightCm = newValue
            case .neck: neckCm = newValue
            case .shoulders: shouldersCm = newValue
            case .chest: chestCm = newValue
            case .waist: waistCm = newValue
            case .hips: hipsCm = newValue
            case .leftArm: leftArmCm = newValue
            case .rightArm: rightArmCm = newValue
            case .leftForearm: leftForearmCm = newValue
            case .rightForearm: rightForearmCm = newValue
            case .leftThigh: leftThighCm = newValue
            case .rightThigh: rightThighCm = newValue
            case .leftCalf: leftCalfCm = newValue
            case .rightCalf: rightCalfCm = newValue
            }
        }
    }

    /// The fields that hold a value, in the order of `MeasurementField.allCases`.
    var filledFields: [MeasurementField] {
        MeasurementField.allCases.filter { self[$0] != nil }
    }

    var isEmpty: Bool { filledFields.isEmpty }

    /// The fields the body-fat formula reads (section 6.4).
    var bodyMetricSnapshot: BodyMetricSnapshot {
        BodyMetricSnapshot(takenAt: takenAt, heightCm: heightCm, neckCm: neckCm, waistCm: waistCm, hipsCm: hipsCm)
    }
}

/// What a record must satisfy before it is saved.
nonisolated enum MeasurementRules {
    /// Values outside these ranges are typing mistakes.
    static let weightRangeKg: ClosedRange<Double> = 1...500
    static let heightRangeCm: ClosedRange<Double> = ProfileRules.heightRangeCm
    static let circumferenceRangeCm: ClosedRange<Double> = 1...300

    static func range(for field: MeasurementField) -> ClosedRange<Double> {
        switch field.kind {
        case .weight: weightRangeKg
        case .height: heightRangeCm
        case .circumference: circumferenceRangeCm
        }
    }

    nonisolated enum Problem: Equatable, Hashable, Sendable {
        /// A record must hold at least one value.
        case empty
        /// A record can't be dated in the future.
        case futureDate
        case outOfRange(MeasurementField)
    }

    /// Everything wrong with `values`; empty means it can be saved.
    static func problems(_ values: MeasurementValues, now: Date) -> [Problem] {
        var problems: [Problem] = []
        if values.isEmpty { problems.append(.empty) }
        if values.takenAt > now { problems.append(.futureDate) }
        for field in values.filledFields {
            guard let value = values[field] else { continue }
            if !value.isFinite || !range(for: field).contains(value) {
                problems.append(.outOfRange(field))
            }
        }
        return problems
    }
}

/// Turns a stored value into the number shown in the user's units, and back
/// (FR-SE-1). Heights in imperial are typed as feet and inches instead, through
/// `ProfileRules.height(feetText:inchesText:)`.
nonisolated enum MeasurementUnits {
    static func display(_ metric: Double, _ field: MeasurementField, _ system: UnitSystem) -> Double {
        switch field.kind {
        case .weight: DisplayUnits.displayWeight(kg: metric, system)
        case .height, .circumference: DisplayUnits.displayLength(cm: metric, DisplayUnits.lengthUnit(system))
        }
    }

    static func metric(fromDisplay value: Double, _ field: MeasurementField, _ system: UnitSystem) -> Double {
        switch field.kind {
        case .weight: DisplayUnits.kilograms(fromDisplay: value, system)
        case .height, .circumference: DisplayUnits.centimetres(fromDisplay: value, DisplayUnits.lengthUnit(system))
        }
    }
}

/// Reads the measurement form (FR-BM-1): text typed in the user's units becomes
/// a metric record, or a list of problems.
nonisolated enum MeasurementInput {
    nonisolated enum Problem: Equatable, Hashable, Sendable {
        case notNumber(MeasurementField)
        case outOfRange(MeasurementField)
        case empty
        case futureDate
    }

    /// - Parameters:
    ///   - base: the record being edited (or a new empty one); its id is kept,
    ///     and fields in `unchanged` keep its unrounded value (section 6.5).
    ///   - texts: what is typed per field, in display units. Empty means no value.
    ///   - feet, inches: the height in imperial, typed as feet and inches.
    static func values(
        base: MeasurementValues,
        takenAt: Date,
        texts: [MeasurementField: String],
        feet: String,
        inches: String,
        unchanged: Set<MeasurementField>,
        system: UnitSystem,
        now: Date
    ) -> (values: MeasurementValues, problems: [Problem]) {
        var values = base
        values.takenAt = takenAt
        var problems: [Problem] = []

        for field in MeasurementField.allCases {
            if unchanged.contains(field) {
                values[field] = base[field]
                continue
            }
            if field == .height && system == .imperial {
                switch ProfileRules.height(feetText: feet, inchesText: inches) {
                case .success(let cm): values.heightCm = cm
                case .failure(.notNumber): problems.append(.notNumber(.height))
                case .failure(.outOfRange): problems.append(.outOfRange(.height))
                }
                continue
            }
            let text = (texts[field] ?? "").trimmingCharacters(in: .whitespaces)
            if text.isEmpty {
                values[field] = nil
            } else if let number = NumberInput.decimal(text) {
                values[field] = MeasurementUnits.metric(fromDisplay: number, field, system)
            } else {
                problems.append(.notNumber(field))
            }
        }

        guard problems.isEmpty else { return (values, problems) }
        for problem in MeasurementRules.problems(values, now: now) {
            switch problem {
            case .empty: problems.append(.empty)
            case .futureDate: problems.append(.futureDate)
            case .outOfRange(let field): problems.append(.outOfRange(field))
            }
        }
        return (values, problems)
    }
}
