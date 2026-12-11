import Foundation

/// One body-weight reading, copied out of a Measurement so Domain stays storage-free.
nonisolated struct BodyWeightSample: Equatable, Sendable {
    var takenAt: Date
    var weightKg: Double
}

/// Section 6.1: the weight used for statistics.
nonisolated enum EffectiveLoad {
    /// The latest body weight taken on or before `date`, or nil if there is none.
    /// Using the weight at that date (not today's) keeps old PRs unchanged.
    static func bodyWeight(at date: Date, from samples: [BodyWeightSample]) -> Double? {
        samples
            .filter { $0.takenAt <= date }
            .max { $0.takenAt < $1.takenAt }?
            .weightKg
    }

    /// Free weight: the logged weight. Bodyweight: body weight + added weight,
    /// or nil when no body weight is known (FR-WL-7). Cardio has no load.
    static func load(exerciseType: ExerciseType, loggedWeightKg: Double, bodyWeightKg: Double?) -> Double? {
        switch exerciseType {
        case .freeWeight:
            return loggedWeightKg
        case .bodyweight:
            guard let bodyWeightKg else { return nil }
            return bodyWeightKg + loggedWeightKg
        case .cardio:
            return nil
        }
    }
}
