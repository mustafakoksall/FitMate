import Foundation

/// The sets of one exercise logged in one session.
nonisolated struct ExerciseSession: Identifiable, Equatable, Sendable {
    /// The session's id.
    var id: UUID
    var startedAt: Date
    var sets: [SetRecord]
}

/// FR-ST-1 and FR-ST-2: one weight exercise over time.
nonisolated struct StrengthStats: Equatable, Sendable {
    /// The best effective load of each session, oldest first.
    var bestLoads: [StatsPoint] = []
    /// The best e1RM of each session, oldest first. Sessions with only sets
    /// above 20 reps have none (CALC-1).
    var bestE1RMs: [StatsPoint] = []
    /// The set that holds the all-time max weight PR (section 6.2).
    var record: LoggedSet?
    /// The session the PR was set in: its point in `bestLoads` is the one to highlight.
    var recordSessionID: UUID?
    /// Some bodyweight sets have no body weight on or before their date, so they
    /// have no effective load and are left out (section 6.1).
    var isMissingBodyWeight = false

    init() {}

    init(sessions: [ExerciseSession], exerciseType: ExerciseType, bodyWeights: [BodyWeightSample]) {
        let history = BodyWeightHistory(bodyWeights)
        var sessionBests: [(sessionID: UUID, set: LoggedSet)] = []
        for session in sessions.sorted(by: { $0.startedAt < $1.startedAt }) {
            let sets = EffectiveLoad.loggedSets(session.sets, exerciseType: exerciseType, bodyWeights: history)
            if sets.count < session.sets.count { isMissingBodyWeight = true }
            if let best = PersonalRecord.maxWeight(in: sets) {
                sessionBests.append((session.id, best))
                bestLoads.append(StatsPoint(id: session.id, date: session.startedAt, value: best.loadKg))
            }
            if let best = OneRepMax.best(in: sets) {
                bestE1RMs.append(StatsPoint(
                    id: session.id, date: session.startedAt, value: best.valueKg,
                    isRoughEstimate: best.reliability == .roughEstimate
                ))
            }
        }
        // The best of the session bests is the best of every set.
        record = PersonalRecord.maxWeight(in: sessionBests.map(\.set))
        recordSessionID = sessionBests.first { $0.set.id == record?.id }?.sessionID
    }
}

/// One logged cardio entry, as the charts need it.
nonisolated struct CardioRecord: Identifiable, Equatable, Sendable {
    var id: UUID
    var sessionStart: Date
    /// Order of the entry inside its session.
    var position: Int
    var distanceKm: Double?
    /// Typed by the user and optional (FR-CA-3).
    var paceSecondsPerKm: Double?
}

/// FR-ST-3: one cardio activity over time, one point per entry. Pace is shown
/// as it was typed and never worked out from time and distance (FR-CA-3).
nonisolated struct CardioStats: Equatable, Sendable {
    var distances: [StatsPoint] = []
    var paces: [StatsPoint] = []

    init() {}

    init(records: [CardioRecord]) {
        let ordered = records.sorted { ($0.sessionStart, $0.position) < ($1.sessionStart, $1.position) }
        distances = ordered.compactMap { record in
            record.distanceKm.map { StatsPoint(id: record.id, date: record.sessionStart, value: $0) }
        }
        paces = ordered.compactMap { record in
            guard let pace = record.paceSecondsPerKm, pace > 0 else { return nil }
            return StatsPoint(id: record.id, date: record.sessionStart, value: pace)
        }
    }
}
