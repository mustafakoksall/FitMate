import Foundation

/// One body-weight reading, copied out of a Measurement so Domain stays storage-free.
nonisolated struct BodyWeightSample: Equatable, Sendable {
    var takenAt: Date
    var weightKg: Double
}

/// Every body-weight reading, sorted once so each lookup is fast. A chart looks
/// up one body weight per session, over years of sessions.
nonisolated struct BodyWeightHistory: Sendable {
    private let samples: [BodyWeightSample]

    init(_ samples: [BodyWeightSample]) {
        self.samples = samples.sorted { $0.takenAt < $1.takenAt }
    }

    /// The latest body weight taken on or before `date`, or nil if there is none.
    func weight(at date: Date) -> Double? {
        // Binary search: `low` ends at the first sample after `date`.
        var low = 0
        var high = samples.count
        while low < high {
            let middle = (low + high) / 2
            if samples[middle].takenAt <= date { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? samples[low - 1].weightKg : nil
    }
}

/// Section 6.1: the weight used for statistics.
nonisolated enum EffectiveLoad {
    /// The latest body weight taken on or before `date`, or nil if there is none.
    /// Using the weight at that date (not today's) keeps old PRs unchanged.
    static func bodyWeight(at date: Date, from samples: [BodyWeightSample]) -> Double? {
        BodyWeightHistory(samples).weight(at: date)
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

    /// Stored sets with their effective load worked out. Bodyweight sets use the
    /// body weight at their session's start; those with none on record are left out.
    static func loggedSets(
        _ records: [SetRecord],
        exerciseType: ExerciseType,
        bodyWeights: BodyWeightHistory
    ) -> [LoggedSet] {
        records.compactMap { record in
            let bodyWeight = exerciseType == .bodyweight ? bodyWeights.weight(at: record.sessionStart) : nil
            guard let load = load(
                exerciseType: exerciseType, loggedWeightKg: record.weightKg, bodyWeightKg: bodyWeight
            ) else { return nil }
            return LoggedSet(id: record.id, sessionStart: record.sessionStart,
                             position: record.position, reps: record.reps, loadKg: load)
        }
    }
}
