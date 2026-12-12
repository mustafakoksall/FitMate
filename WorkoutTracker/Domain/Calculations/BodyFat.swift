import Foundation

/// The measurements the US Navy formula needs, all in centimetres.
nonisolated struct BodyFatInputs: Equatable, Sendable {
    var heightCm: Double?
    var neckCm: Double?
    var waistCm: Double?
    var hipsCm: Double?
}

/// Names of the inputs, so a screen can say which one is missing (FR-BM-3).
nonisolated enum BodyFatInput: String, CaseIterable, Hashable, Sendable {
    case height, neck, waist, hips
}

nonisolated enum BodyFatResult: Equatable, Sendable {
    /// Body fat in percent, rounded to 0.1.
    case percent(Double)
    /// These inputs are needed before a value can be calculated.
    case missing(Set<BodyFatInput>)
    /// The inputs can't give a result (e.g. waist not larger than neck).
    case invalid
}

/// A body-fat estimate with where its inputs came from (section 6.4).
nonisolated struct BodyFatEstimate: Equatable, Sendable {
    /// Nil when the profile has no sex, so no formula can be chosen.
    var result: BodyFatResult?
    /// The date of the record each formula input was taken from.
    var inputDates: [BodyFatInput: Date]

    var isMissingSex: Bool { result == nil }
}

/// One measurement record's body-fat fields, copied out of storage.
nonisolated struct BodyMetricSnapshot: Equatable, Sendable {
    var takenAt: Date
    var heightCm: Double?
    var neckCm: Double?
    var waistCm: Double?
    var hipsCm: Double?

    func value(of input: BodyFatInput) -> Double? {
        switch input {
        case .height: heightCm
        case .neck: neckCm
        case .waist: waistCm
        case .hips: hipsCm
        }
    }
}

/// Section 6.4: body fat % with the US Navy method. Calculated, never stored.
nonisolated enum BodyFat {
    static func requiredInputs(for sex: Sex) -> Set<BodyFatInput> {
        switch sex {
        case .male: [.height, .neck, .waist]
        case .female: [.height, .neck, .waist, .hips]
        }
    }

    static func navy(sex: Sex, inputs: BodyFatInputs) -> BodyFatResult {
        let values: [BodyFatInput: Double?] = [
            .height: inputs.heightCm, .neck: inputs.neckCm,
            .waist: inputs.waistCm, .hips: inputs.hipsCm,
        ]
        let missing = requiredInputs(for: sex).filter { values[$0] == .some(nil) }
        guard missing.isEmpty else { return .missing(missing) }

        let height = inputs.heightCm ?? 0
        let neck = inputs.neckCm ?? 0
        let waist = inputs.waistCm ?? 0
        let hips = inputs.hipsCm ?? 0

        let girth: Double
        let density: Double
        switch sex {
        case .male:
            girth = waist - neck
            guard height > 0, girth > 0 else { return .invalid }
            density = 1.0324 - 0.19077 * log10(girth) + 0.15456 * log10(height)
        case .female:
            girth = waist + hips - neck
            guard height > 0, girth > 0 else { return .invalid }
            density = 1.29579 - 0.35004 * log10(girth) + 0.22100 * log10(height)
        }
        guard density > 0 else { return .invalid }
        let percent = 495 / density - 450
        guard percent.isFinite else { return .invalid }
        return .percent(UnitConversion.roundedToTenth(percent))
    }

    /// Section 6.4 for one moment: the inputs from the latest records on or
    /// before `date`, the date each came from, and the result. Without a sex in
    /// the profile there is no formula to pick, so `result` is nil.
    static func estimate(at date: Date, sex: Sex?, records: [BodyMetricSnapshot]) -> BodyFatEstimate {
        let resolved = resolveInputs(at: date, from: records)
        guard let sex else {
            return BodyFatEstimate(result: nil, inputDates: [:])
        }
        let used = requiredInputs(for: sex)
        return BodyFatEstimate(
            result: navy(sex: sex, inputs: resolved.inputs),
            inputDates: resolved.dates.filter { used.contains($0.key) }
        )
    }

    /// A record shows its own body-fat estimate only if it holds one of the
    /// circumferences the formula reads. A weight-only record would otherwise
    /// show a value made entirely of older records.
    static func showsEstimate(for record: BodyMetricSnapshot) -> Bool {
        record.neckCm != nil || record.waistCm != nil || record.hipsCm != nil
    }

    /// Picks each input from the latest record on or before `date` that has it,
    /// and returns the date each one came from, so the screen can show them (6.4).
    static func resolveInputs(
        at date: Date,
        from records: [BodyMetricSnapshot]
    ) -> (inputs: BodyFatInputs, dates: [BodyFatInput: Date]) {
        let newestFirst = records
            .filter { $0.takenAt <= date }
            .sorted { $0.takenAt > $1.takenAt }

        var found: [BodyFatInput: (value: Double, date: Date)] = [:]
        for input in BodyFatInput.allCases {
            if let record = newestFirst.first(where: { $0.value(of: input) != nil }),
               let value = record.value(of: input) {
                found[input] = (value, record.takenAt)
            }
        }
        let inputs = BodyFatInputs(
            heightCm: found[.height]?.value,
            neckCm: found[.neck]?.value,
            waistCm: found[.waist]?.value,
            hipsCm: found[.hips]?.value
        )
        return (inputs, found.mapValues(\.date))
    }
}
