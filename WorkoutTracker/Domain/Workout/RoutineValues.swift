import Foundation

// Domain layer: pure Swift. Plain snapshots of routines and the rules for
// editing them (FR-RT-1 to FR-RT-3), so screens never touch database rows.

/// One exercise in a routine, as the routine screen shows it.
nonisolated struct RoutineItemDetail: Identifiable, Equatable, Sendable {
    var id: UUID
    var exerciseID: UUID
    /// The name as stored; screens show the translated library name when there is one.
    var exerciseName: String
    var exerciseType: ExerciseType
    /// How many sets the user plans to do, if they set a plan (FR-RT-2).
    var plannedSetCount: Int?
}

/// One routine with its ordered items.
nonisolated struct RoutineDetail: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var items: [RoutineItemDetail]

    var exerciseIDs: [UUID] { items.map(\.exerciseID) }
}

/// Limits and checks for routine input.
nonisolated enum RoutineRules {
    /// A routine never holds more exercises than one session can (FR-WL-4),
    /// so starting a session from it never drops any.
    static let maxItems = SessionLimits.maxEntries
    /// The planned set counts the user can pick.
    static let plannedSetRange = 1...20

    /// The name to store, or nil when it is blank.
    static func name(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Nil (no plan) is always allowed; a number must be in `plannedSetRange`.
    static func isValid(plannedSetCount: Int?) -> Bool {
        plannedSetCount.map(plannedSetRange.contains) ?? true
    }

    /// Brings a count into `plannedSetRange`, e.g. a 25-set workout saved as a routine plans 20.
    static func clamped(plannedSetCount: Int?) -> Int? {
        plannedSetCount.map { min(max($0, plannedSetRange.lowerBound), plannedSetRange.upperBound) }
    }
}

/// "Is this workout already saved as a routine?" (FR-WL-1).
nonisolated enum RoutineMatch {
    /// The first routine with exactly these exercises in this order, ignoring
    /// planned set counts. An empty list never matches.
    static func matching(exerciseIDs: [UUID], in routines: [RoutineDetail]) -> RoutineDetail? {
        guard !exerciseIDs.isEmpty else { return nil }
        return routines.first { $0.exerciseIDs == exerciseIDs }
    }
}
