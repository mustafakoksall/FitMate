import Foundation

// Domain layer: pure Swift. Plain snapshots of a workout, so screens and rules
// never touch database rows (NFR-8). Storage builds them; Features shows them.
// All values are metric (FR-SE-1): kilograms, kilometres, metres, seconds.

/// Reps and weight of one set. For bodyweight exercises the weight is the added weight only.
nonisolated struct SetValues: Equatable, Sendable {
    var reps: Int
    var weightKg: Double
}

/// One logged set as the session screen shows it.
nonisolated struct SetDetail: Identifiable, Equatable, Sendable {
    var id: UUID
    var reps: Int
    var weightKg: Double

    var values: SetValues { SetValues(reps: reps, weightKg: weightKg) }
}

/// One exercise performed in a session.
nonisolated struct EntryDetail: Identifiable, Equatable, Sendable {
    var id: UUID
    var exerciseID: UUID
    /// The name as stored; screens show the translated library name when there is one.
    var exerciseName: String
    var exerciseType: ExerciseType
    var cardioActivity: CardioActivity?
    /// Weight exercises only, in order.
    var sets: [SetDetail]
    /// Cardio exercises only.
    var cardio: CardioValues
    /// Set while the entry's own stopwatch runs (FR-CA-2).
    var cardioStartedAt: Date?

    var isCardio: Bool { exerciseType == .cardio }
    /// FR-CA-3: a cardio entry needs a distance.
    var isMissingDistance: Bool { isCardio && cardio.distanceKm == nil }
}

/// One session with its ordered entries.
nonisolated struct SessionDetail: Identifiable, Equatable, Sendable {
    var id: UUID
    var startedAt: Date
    /// Nil while the session is running (FR-WL-2, FR-WL-10).
    var endedAt: Date?
    var entries: [EntryDetail]

    var isRunning: Bool { endedAt == nil }
    /// No exercises: finishing discards it instead of saving it.
    var isEmpty: Bool { entries.isEmpty }
    var setCount: Int { entries.reduce(0) { $0 + $1.sets.count } }
    var entriesMissingDistance: [EntryDetail] { entries.filter(\.isMissingDistance) }
}

/// A line in the list of past sessions.
nonisolated struct SessionSummary: Identifiable, Equatable, Sendable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date?
    var entryCount: Int
    var setCount: Int
}

/// A line in the "Start from routine" menu.
nonisolated struct RoutineSummary: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var itemCount: Int
}

/// One stored set of an exercise from any session, for PR checks (section 6.2).
/// The weight is as stored (added weight for bodyweight exercises).
nonisolated struct SetRecord: Equatable, Sendable {
    var id: UUID
    var sessionStart: Date
    /// Order inside the session: entry order first, then set order.
    var position: Int
    var reps: Int
    var weightKg: Double
}
