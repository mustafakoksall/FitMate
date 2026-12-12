import Foundation
import Observation

/// The state behind one session's screen, running or finished. Every change goes
/// straight to the repository, which saves it at once (NFR-3), then the screen
/// reloads from storage so it always shows what is really saved.
@Observable
final class SessionEditor {
    let sessionID: UUID
    /// Nil once the session has been deleted.
    private(set) var detail: SessionDetail?
    /// Sets that were a new max weight PR when logged (FR-WL-8).
    private(set) var prSetIDs: Set<UUID> = []
    /// The sets of the last earlier session, per exercise id (NFR-5 hints).
    private(set) var lastSessionSets: [UUID: [SetValues]] = [:]
    /// Every recorded body weight, for bodyweight loads (FR-WL-6).
    private(set) var bodyWeights: [BodyWeightSample] = []
    /// Every routine, to tell whether this workout is already saved as one (FR-WL-1).
    private(set) var savedRoutines: [RoutineDetail] = []
    /// A problem to show in an alert.
    var message: LocalizedStringResource?

    @ObservationIgnored private let sessions: any SessionRepository
    @ObservationIgnored private let measurements: any MeasurementRepository
    @ObservationIgnored private let routines: any RoutineRepository
    @ObservationIgnored private let didChange: () -> Void

    init(
        sessionID: UUID,
        sessions: any SessionRepository,
        measurements: any MeasurementRepository,
        routines: any RoutineRepository,
        didChange: @escaping () -> Void
    ) {
        self.sessionID = sessionID
        self.sessions = sessions
        self.measurements = measurements
        self.routines = routines
        self.didChange = didChange
        reload()
    }

    func reload() {
        do {
            let detail = try sessions.detail(id: sessionID)
            self.detail = detail
            bodyWeights = try measurements.bodyWeightSamples()
            savedRoutines = try routines.details()
            guard let detail else {
                prSetIDs = []
                lastSessionSets = [:]
                return
            }
            var prs = Set<UUID>()
            var last: [UUID: [SetValues]] = [:]
            for entry in detail.entries where entry.exerciseType.isWeight && last[entry.exerciseID] == nil {
                last[entry.exerciseID] = try sessions.lastSessionSets(exerciseID: entry.exerciseID, before: detail.startedAt)
                prs.formUnion(PersonalRecord.newPRSetIDs(
                    try sessions.setRecords(exerciseID: entry.exerciseID),
                    exerciseType: entry.exerciseType,
                    bodyWeights: bodyWeights
                ))
            }
            prSetIDs = prs
            lastSessionSets = last
        } catch {
            assertionFailure("Loading the session failed: \(error)")
        }
    }

    // MARK: Reading

    /// Body weight on the session's start (section 6.1), or nil if none was recorded.
    var bodyWeightKg: Double? {
        detail.flatMap { EffectiveLoad.bodyWeight(at: $0.startedAt, from: bodyWeights) }
    }

    /// FR-WL-7: a bodyweight set needs a body weight before it can be shown.
    func needsBodyWeight(for entry: EntryDetail) -> Bool {
        entry.exerciseType == .bodyweight && bodyWeightKg == nil
    }

    func load(of set: SetDetail, in entry: EntryDetail) -> SetLoad {
        SetLoad.describe(exerciseType: entry.exerciseType, loggedWeightKg: set.weightKg, bodyWeightKg: bodyWeightKg)
    }

    /// The hint for the next set of `entry` (NFR-5), metric.
    func nextSetHint(for entry: EntryDetail) -> SetValues? {
        SetHints.hint(
            forSetAt: entry.sets.count,
            lastSession: lastSessionSets[entry.exerciseID] ?? [],
            thisSession: entry.sets.map(\.values)
        )
    }

    /// The routine that already holds exactly this workout's exercises, in this
    /// order, if any. Finish then offers no "Save as routine" (FR-WL-1).
    var savedRoutineName: String? {
        guard let detail else { return nil }
        return RoutineMatch.matching(exerciseIDs: detail.entries.map(\.exerciseID), in: savedRoutines)?.name
    }

    // MARK: Session

    func setTimes(start: Date, end: Date) {
        perform { try sessions.setTimes(sessionID: sessionID, start: start, end: end, now: .now) }
    }

    /// Ends the session. With a routine name, the exercises are also saved as
    /// a new routine (FR-WL-1); without one, nothing else is saved. A workout
    /// already saved as a routine is never saved again.
    @discardableResult
    func finish(at date: Date, saveAsRoutineNamed routineName: String?) -> Bool {
        perform {
            if let routineName, let detail, savedRoutineName == nil {
                let items = detail.entries.map { entry in
                    (exerciseID: entry.exerciseID, plannedSetCount: entry.sets.isEmpty ? nil : entry.sets.count)
                }
                try routines.create(name: routineName, items: items)
            }
            try sessions.finish(sessionID: sessionID, at: date)
        }
    }

    @discardableResult
    func delete() -> Bool {
        perform { try sessions.deleteSession(id: sessionID) }
    }

    // MARK: Entries

    func addEntry(exerciseID: UUID) {
        perform { try sessions.addEntry(sessionID: sessionID, exerciseID: exerciseID) }
    }

    func deleteEntry(id: UUID) {
        perform { try sessions.deleteEntry(id: id) }
    }

    func moveEntries(to entryIDs: [UUID]) {
        perform { try sessions.moveEntries(sessionID: sessionID, to: entryIDs) }
    }

    // MARK: Sets

    @discardableResult
    func addSet(entryID: UUID, reps: Int, weightKg: Double) -> Bool {
        perform { try sessions.addSet(entryID: entryID, reps: reps, weightKg: weightKg) }
    }

    @discardableResult
    func updateSet(id: UUID, reps: Int, weightKg: Double) -> Bool {
        perform { try sessions.updateSet(id: id, reps: reps, weightKg: weightKg) }
    }

    func deleteSet(id: UUID) {
        perform { try sessions.deleteSet(id: id) }
    }

    /// FR-WL-7: saved as a measurement dated at the session start, so this
    /// session's bodyweight sets can use it (section 6.1 looks on or before the start).
    @discardableResult
    func recordBodyWeight(kg: Double) -> Bool {
        guard let start = detail?.startedAt else { return false }
        return perform { try measurements.recordBodyWeight(kg: kg, at: min(start, .now)) }
    }

    // MARK: Cardio

    @discardableResult
    func updateCardio(entryID: UUID, _ values: CardioValues) -> Bool {
        perform { try sessions.updateCardio(entryID: entryID, values) }
    }

    func startCardioStopwatch(entryID: UUID) {
        perform { try sessions.startCardioStopwatch(entryID: entryID, at: .now) }
    }

    func stopCardioStopwatch(entryID: UUID, at date: Date = .now) {
        perform { try sessions.stopCardioStopwatch(entryID: entryID, at: date) }
    }

    // MARK: Helpers

    @discardableResult
    private func perform(_ action: () throws -> Void) -> Bool {
        defer {
            reload()
            didChange()
        }
        do {
            try action()
            return true
        } catch {
            message = WorkoutMessage.text(for: error)
            return false
        }
    }
}
