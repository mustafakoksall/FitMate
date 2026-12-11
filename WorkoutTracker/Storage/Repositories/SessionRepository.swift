import Foundation
import SwiftData

/// Reads and writes workout sessions, their entries and sets (FR-WL-*).
protocol SessionRepository {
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
}

final class SwiftDataSessionRepository: SessionRepository {
    static let maxEntriesPerSession = 50
    static let maxSetsPerSession = 100

    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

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
        guard existing.count < Self.maxEntriesPerSession else { throw RepositoryError.tooManyEntries }
        let nextIndex = (existing.map(\.sortIndex).max() ?? -1) + 1
        let entry = ExerciseEntry(exercise: exercise, sortIndex: nextIndex)
        context.insert(entry)
        entry.session = session
        try context.save()
        return entry
    }

    @discardableResult
    func addSet(to entry: ExerciseEntry, reps: Int, weightKg: Double) throws -> WorkoutSet {
        guard reps >= 1, weightKg >= 0, weightKg.isFinite else { throw RepositoryError.invalidSet }
        let sessionSetCount = (entry.session?.entries ?? []).reduce(0) { $0 + ($1.sets?.count ?? 0) }
        guard sessionSetCount < Self.maxSetsPerSession else { throw RepositoryError.tooManySets }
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
}
