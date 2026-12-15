import Foundation
import SwiftData

/// Reads and writes workout sessions, their entries and sets (FR-WL-*, FR-CA-*).
/// Every write is saved at once, never only on Finish (NFR-3).
protocol SessionRepository {
    // MARK: Row-based API (tests, previews)

    /// All sessions, newest first.
    func all() throws -> [Session]
    /// Sessions that started inside `interval`, oldest first (calendar, FR-CL-*).
    func sessions(in interval: DateInterval) throws -> [Session]
    /// The unfinished session, if any (FR-WL-10).
    func runningSession() throws -> Session?
    func fetch(id: UUID) throws -> Session?
    @discardableResult
    func create(startedAt: Date, endedAt: Date?) throws -> Session
    @discardableResult
    func addEntry(to session: Session, exercise: Exercise) throws -> ExerciseEntry
    @discardableResult
    func addSet(to entry: ExerciseEntry, reps: Int, weightKg: Double) throws -> WorkoutSet
    func deleteEntry(_ entry: ExerciseEntry) throws
    func deleteSet(_ set: WorkoutSet) throws
    func save() throws
    /// Deletes the session with all its entries and sets (FR-WL-9).
    func delete(_ session: Session) throws

    // MARK: Value-based API (screens)

    func detail(id: UUID) throws -> SessionDetail?
    func runningSessionID() throws -> UUID?
    /// Finished sessions, newest first.
    func finishedSummaries() throws -> [SessionSummary]
    /// One session's line, running or finished; nil if it was deleted.
    func summary(id: UUID) throws -> SessionSummary?
    /// Starts a free session (FR-WL-1). Throws if one is already running.
    func startSession(at date: Date) throws -> UUID
    /// Starts a session with a copy of the routine's exercises (FR-WL-1, FR-RT-3).
    func startSession(fromRoutine routineID: UUID, at date: Date) throws -> UUID
    /// A finished session typed in by hand (FR-WL-3).
    func logPastSession(start: Date, end: Date, now: Date) throws -> UUID
    @discardableResult
    func addEntry(sessionID: UUID, exerciseID: UUID) throws -> UUID
    func deleteEntry(id: UUID) throws
    /// Saves `entryIDs` as the session's new entry order (FR-WL-4).
    func moveEntries(sessionID: UUID, to entryIDs: [UUID]) throws
    @discardableResult
    func addSet(entryID: UUID, reps: Int, weightKg: Double) throws -> UUID
    func updateSet(id: UUID, reps: Int, weightKg: Double) throws
    func deleteSet(id: UUID) throws
    /// Edits a finished session's start and end (FR-WL-3).
    func setTimes(sessionID: UUID, start: Date, end: Date, now: Date) throws
    /// Ends a running session, stopping any running cardio stopwatch.
    /// Throws `emptySession` when it has no exercises: delete it instead.
    func finish(sessionID: UUID, at date: Date) throws
    func deleteSession(id: UUID) throws
    func updateCardio(entryID: UUID, _ values: CardioValues) throws
    func startCardioStopwatch(entryID: UUID, at date: Date) throws
    func stopCardioStopwatch(entryID: UUID, at date: Date) throws
    /// The sets of the latest earlier session that logged this exercise (NFR-5 hints).
    func lastSessionSets(exerciseID: UUID, before date: Date) throws -> [SetValues]
    /// Every set ever logged for this exercise, for PR checks (FR-WL-8).
    func setRecords(exerciseID: UUID) throws -> [SetRecord]
    /// The same sets grouped by session, for the Stats charts (FR-ST-1, FR-ST-2).
    func exerciseSessions(exerciseID: UUID) throws -> [ExerciseSession]
    /// Every entry logged for a cardio activity, whichever exercise it was (FR-ST-3).
    func cardioRecords(activity: CardioActivity) throws -> [CardioRecord]
    /// Finished sessions that started inside `interval`, oldest first, with
    /// whether they hold weight and cardio entries (FR-CL-2, FR-CL-3).
    func calendarItems(in interval: DateInterval) throws -> [CalendarSessionItem]
}

final class SwiftDataSessionRepository: SessionRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: Row-based API

    func all() throws -> [Session] {
        try context.fetch(FetchDescriptor<Session>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)]))
    }

    func sessions(in interval: DateInterval) throws -> [Session] {
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<Session>(
            predicate: #Predicate { $0.startedAt >= start && $0.startedAt < end },
            sortBy: [SortDescriptor(\.startedAt)]
        )
        return try context.fetch(descriptor)
    }

    func runningSession() throws -> Session? {
        var descriptor = FetchDescriptor<Session>(
            predicate: #Predicate { $0.endedAt == nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func fetch(id: UUID) throws -> Session? {
        var descriptor = FetchDescriptor<Session>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func create(startedAt: Date, endedAt: Date? = nil) throws -> Session {
        let session = Session(startedAt: startedAt, endedAt: endedAt)
        context.insert(session)
        try context.save()
        return session
    }

    @discardableResult
    func addEntry(to session: Session, exercise: Exercise) throws -> ExerciseEntry {
        let existing = session.entries ?? []
        guard existing.count < SessionLimits.maxEntries else { throw RepositoryError.tooManyEntries }
        let nextIndex = (existing.map(\.sortIndex).max() ?? -1) + 1
        let entry = ExerciseEntry(exercise: exercise, sortIndex: nextIndex)
        context.insert(entry)
        entry.session = session
        try context.save()
        return entry
    }

    @discardableResult
    func addSet(to entry: ExerciseEntry, reps: Int, weightKg: Double) throws -> WorkoutSet {
        guard SetInput.isValid(reps: reps, weightKg: weightKg) else { throw RepositoryError.invalidSet }
        let sessionSetCount = (entry.session?.entries ?? []).reduce(0) { $0 + ($1.sets?.count ?? 0) }
        guard sessionSetCount < SessionLimits.maxSets else { throw RepositoryError.tooManySets }
        let nextIndex = ((entry.sets ?? []).map(\.sortIndex).max() ?? -1) + 1
        let set = WorkoutSet(sortIndex: nextIndex, reps: reps, weightKg: weightKg)
        context.insert(set)
        set.entry = entry
        try context.save()
        return set
    }

    func deleteEntry(_ entry: ExerciseEntry) throws {
        context.delete(entry)
        try context.save()
    }

    func deleteSet(_ set: WorkoutSet) throws {
        context.delete(set)
        try context.save()
    }

    func save() throws {
        try context.save()
    }

    func delete(_ session: Session) throws {
        context.delete(session)
        try context.save()
    }

    // MARK: Value-based API

    func detail(id: UUID) throws -> SessionDetail? {
        try fetch(id: id).map { Self.detail(of: $0) }
    }

    func runningSessionID() throws -> UUID? {
        try runningSession()?.id
    }

    func finishedSummaries() throws -> [SessionSummary] {
        var descriptor = FetchDescriptor<Session>(
            predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.relationshipKeyPathsForPrefetching = [\.entries]
        let sessions = try context.fetch(descriptor)
        // Counting through `entry.sets` would run one query per entry; with years
        // of data, reading every set once is faster (NFR-4).
        var setCounts: [PersistentIdentifier: Int] = [:]
        for set in try context.fetch(FetchDescriptor<WorkoutSet>()) {
            if let entryID = set.entry?.persistentModelID { setCounts[entryID, default: 0] += 1 }
        }
        return sessions.map { session in
            Self.summary(of: session) { setCounts[$0.persistentModelID, default: 0] }
        }
    }

    func summary(id: UUID) throws -> SessionSummary? {
        try fetch(id: id).map { session in Self.summary(of: session) { $0.sets?.count ?? 0 } }
    }

    private static func summary(of session: Session, setCount: (ExerciseEntry) -> Int) -> SessionSummary {
        let entries = session.entries ?? []
        return SessionSummary(
            id: session.id,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            entryCount: entries.count,
            setCount: entries.reduce(0) { $0 + setCount($1) }
        )
    }

    func startSession(at date: Date) throws -> UUID {
        guard try runningSession() == nil else { throw RepositoryError.sessionAlreadyRunning }
        return try create(startedAt: date, endedAt: nil).id
    }

    func startSession(fromRoutine routineID: UUID, at date: Date) throws -> UUID {
        guard try runningSession() == nil else { throw RepositoryError.sessionAlreadyRunning }
        let routine = try find(Routine.self, id: routineID)
        let session = Session(startedAt: date)
        context.insert(session)
        // Copies, never links, so editing the routine later leaves this session alone (FR-RT-3).
        for (index, item) in routine.orderedItems.compactMap(\.exercise).prefix(SessionLimits.maxEntries).enumerated() {
            let entry = ExerciseEntry(exercise: item, sortIndex: index)
            context.insert(entry)
            entry.session = session
        }
        try context.save()
        return session.id
    }

    func logPastSession(start: Date, end: Date, now: Date) throws -> UUID {
        guard SessionTimes.problem(start: start, end: end, now: now) == nil else { throw RepositoryError.invalidTimes }
        return try create(startedAt: start, endedAt: end).id
    }

    @discardableResult
    func addEntry(sessionID: UUID, exerciseID: UUID) throws -> UUID {
        let session = try find(Session.self, id: sessionID)
        let exercise = try find(Exercise.self, id: exerciseID)
        return try addEntry(to: session, exercise: exercise).id
    }

    func deleteEntry(id: UUID) throws {
        try deleteEntry(find(ExerciseEntry.self, id: id))
    }

    func moveEntries(sessionID: UUID, to entryIDs: [UUID]) throws {
        let session = try find(Session.self, id: sessionID)
        let entries = session.entries ?? []
        // Only a reordering of the same entries is accepted.
        guard Set(entryIDs) == Set(entries.map(\.id)), entryIDs.count == entries.count else {
            throw RepositoryError.notFound
        }
        let position = Dictionary(uniqueKeysWithValues: entryIDs.enumerated().map { ($1, $0) })
        for entry in entries {
            entry.sortIndex = position[entry.id] ?? entry.sortIndex
        }
        try context.save()
    }

    @discardableResult
    func addSet(entryID: UUID, reps: Int, weightKg: Double) throws -> UUID {
        try addSet(to: find(ExerciseEntry.self, id: entryID), reps: reps, weightKg: weightKg).id
    }

    func updateSet(id: UUID, reps: Int, weightKg: Double) throws {
        guard SetInput.isValid(reps: reps, weightKg: weightKg) else { throw RepositoryError.invalidSet }
        let set = try find(WorkoutSet.self, id: id)
        set.reps = reps
        set.weightKg = weightKg
        try context.save()
    }

    func deleteSet(id: UUID) throws {
        try deleteSet(find(WorkoutSet.self, id: id))
    }

    func setTimes(sessionID: UUID, start: Date, end: Date, now: Date) throws {
        guard SessionTimes.problem(start: start, end: end, now: now) == nil else { throw RepositoryError.invalidTimes }
        let session = try find(Session.self, id: sessionID)
        session.startedAt = start
        session.endedAt = end
        try context.save()
    }

    func finish(sessionID: UUID, at date: Date) throws {
        let session = try find(Session.self, id: sessionID)
        guard date > session.startedAt else { throw RepositoryError.invalidTimes }
        guard !(session.entries ?? []).isEmpty else { throw RepositoryError.emptySession }
        for entry in session.entries ?? [] where entry.cardioStartedAt != nil {
            stopStopwatch(entry, at: date)
        }
        session.endedAt = date
        try context.save()
    }

    func deleteSession(id: UUID) throws {
        try delete(find(Session.self, id: id))
    }

    func updateCardio(entryID: UUID, _ values: CardioValues) throws {
        guard values.problems.isEmpty else { throw RepositoryError.invalidCardio }
        let entry = try find(ExerciseEntry.self, id: entryID)
        entry.durationSeconds = values.durationSeconds
        entry.distanceKm = values.distanceKm
        entry.paceSecondsPerKm = values.paceSecondsPerKm
        entry.elevationGainM = values.elevationGainM
        try context.save()
    }

    func startCardioStopwatch(entryID: UUID, at date: Date) throws {
        let entry = try find(ExerciseEntry.self, id: entryID)
        guard entry.cardioStartedAt == nil else { return }
        entry.cardioStartedAt = date
        try context.save()
    }

    func stopCardioStopwatch(entryID: UUID, at date: Date) throws {
        let entry = try find(ExerciseEntry.self, id: entryID)
        guard entry.cardioStartedAt != nil else { return }
        stopStopwatch(entry, at: date)
        try context.save()
    }

    func lastSessionSets(exerciseID: UUID, before date: Date) throws -> [SetValues] {
        // Newest first, a few at a time: usually the first entry already has sets.
        var descriptor = FetchDescriptor<ExerciseEntry>(
            predicate: #Predicate { entry in
                entry.exercise?.id == exerciseID && (entry.session?.startedAt ?? date) < date
            },
            sortBy: [SortDescriptor(\.session?.startedAt, order: .reverse)]
        )
        let batch = 5
        descriptor.fetchLimit = batch
        while true {
            let entries = try context.fetch(descriptor)
            if let latest = entries.first(where: { !($0.sets ?? []).isEmpty }) {
                return latest.orderedSets.map { SetValues(reps: $0.reps, weightKg: $0.weightKg) }
            }
            guard entries.count == batch else { return [] }
            descriptor.fetchOffset = (descriptor.fetchOffset ?? 0) + batch
        }
    }

    func setRecords(exerciseID: UUID) throws -> [SetRecord] {
        try exerciseSessions(exerciseID: exerciseID).flatMap(\.sets)
    }

    func exerciseSessions(exerciseID: UUID) throws -> [ExerciseSession] {
        var entryDescriptor = FetchDescriptor<ExerciseEntry>(predicate: #Predicate { $0.exercise?.id == exerciseID })
        entryDescriptor.relationshipKeyPathsForPrefetching = [\.session]
        let entries = try context.fetch(entryDescriptor)

        // All their sets in one query: reading `entry.sets` for each entry runs
        // one query per entry, which is slow with years of data (NFR-4).
        let entryIDs = entries.map(\.persistentModelID)
        let setDescriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { set in set.entry.flatMap { entryIDs.contains($0.persistentModelID) } == true }
        )
        let setsByEntry = Dictionary(grouping: try context.fetch(setDescriptor)) { $0.entry?.persistentModelID }

        // An exercise can be in a session twice; both entries belong to one point.
        var sessions: [UUID: ExerciseSession] = [:]
        for entry in entries {
            guard let session = entry.session, let sets = setsByEntry[entry.persistentModelID] else { continue }
            let records = sets.map { set in
                SetRecord(
                    id: set.id,
                    sessionStart: session.startedAt,
                    position: entry.sortIndex * (SessionLimits.maxSets + 1) + set.sortIndex,
                    reps: set.reps,
                    weightKg: set.weightKg
                )
            }
            sessions[session.id, default: ExerciseSession(id: session.id, startedAt: session.startedAt, sets: [])]
                .sets += records
        }
        return sessions.values.sorted { $0.startedAt < $1.startedAt }
    }

    func cardioRecords(activity: CardioActivity) throws -> [CardioRecord] {
        let raw: String? = activity.rawValue
        let exercises = try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.cardioActivityRaw == raw }))
        // A custom exercise such as "Trail run" also counts as running.
        return try exercises.map(\.id).flatMap { exerciseID in
            var descriptor = FetchDescriptor<ExerciseEntry>(predicate: #Predicate { $0.exercise?.id == exerciseID })
            descriptor.relationshipKeyPathsForPrefetching = [\.session]
            return try context.fetch(descriptor).compactMap { entry -> CardioRecord? in
                guard let start = entry.session?.startedAt else { return nil }
                return CardioRecord(
                    id: entry.id, sessionStart: start, position: entry.sortIndex,
                    distanceKm: entry.distanceKm, paceSecondsPerKm: entry.paceSecondsPerKm
                )
            }
        }
    }

    func calendarItems(in interval: DateInterval) throws -> [CalendarSessionItem] {
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<Session>(
            predicate: #Predicate { $0.startedAt >= start && $0.startedAt < end && $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt)]
        )
        return try context.fetch(descriptor).map { session in
            let types = (session.entries ?? []).compactMap { $0.exercise?.type }
            return CalendarSessionItem(
                id: session.id,
                startedAt: session.startedAt,
                endedAt: session.endedAt,
                hasWeight: types.contains { $0.isWeight },
                hasCardio: types.contains(.cardio),
                entryCount: session.entries?.count ?? 0
            )
        }
    }

    // MARK: Helpers

    private func stopStopwatch(_ entry: ExerciseEntry, at date: Date) {
        entry.durationSeconds = SessionClock.cardioElapsed(
            stored: entry.durationSeconds, runningSince: entry.cardioStartedAt, now: date
        )
        entry.cardioStartedAt = nil
    }

    private func find<Model: PersistentModel & Identified>(_ type: Model.Type, id: UUID) throws -> Model {
        var descriptor = FetchDescriptor<Model>(predicate: Model.matching(id))
        descriptor.fetchLimit = 1
        guard let model = try context.fetch(descriptor).first else { throw RepositoryError.notFound }
        return model
    }

    static func detail(of session: Session) -> SessionDetail {
        SessionDetail(
            id: session.id,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            entries: session.orderedEntries.compactMap { entry in
                guard let exercise = entry.exercise else { return nil }
                return EntryDetail(
                    id: entry.id,
                    exerciseID: exercise.id,
                    exerciseName: exercise.name,
                    exerciseType: exercise.type,
                    cardioActivity: exercise.cardioActivity,
                    sets: entry.orderedSets.map { SetDetail(id: $0.id, reps: $0.reps, weightKg: $0.weightKg) },
                    cardio: CardioValues(
                        durationSeconds: entry.durationSeconds,
                        distanceKm: entry.distanceKm,
                        paceSecondsPerKm: entry.paceSecondsPerKm,
                        elevationGainM: entry.elevationGainM
                    ),
                    cardioStartedAt: entry.cardioStartedAt
                )
            }
        )
    }
}

/// Models that can be looked up by their `id`, so one `find` serves them all.
protocol Identified {
    static func matching(_ id: UUID) -> Predicate<Self>
}

extension Session: Identified {
    static func matching(_ id: UUID) -> Predicate<Session> { #Predicate { $0.id == id } }
}

extension ExerciseEntry: Identified {
    static func matching(_ id: UUID) -> Predicate<ExerciseEntry> { #Predicate { $0.id == id } }
}

extension WorkoutSet: Identified {
    static func matching(_ id: UUID) -> Predicate<WorkoutSet> { #Predicate { $0.id == id } }
}

extension Exercise: Identified {
    static func matching(_ id: UUID) -> Predicate<Exercise> { #Predicate { $0.id == id } }
}

extension Routine: Identified {
    static func matching(_ id: UUID) -> Predicate<Routine> { #Predicate { $0.id == id } }
}

extension RoutineItem: Identified {
    static func matching(_ id: UUID) -> Predicate<RoutineItem> { #Predicate { $0.id == id } }
}
