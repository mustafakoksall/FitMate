import Foundation
import Observation

/// The Workout tab's state: the running session, past sessions and routines,
/// as plain values loaded through the repository protocols (NFR-8).
@Observable
final class WorkoutStore {
    /// The unfinished session, if any. It survives quitting the app because it
    /// is simply a stored session with no end time (FR-WL-10).
    private(set) var runningSessionID: UUID?
    /// Finished sessions, newest first.
    private(set) var finished: [SessionSummary] = []
    private(set) var routines: [RoutineSummary] = []
    /// A problem to show in an alert.
    var message: LocalizedStringResource?

    @ObservationIgnored private let sessions: any SessionRepository
    @ObservationIgnored private let measurements: any MeasurementRepository
    @ObservationIgnored private let routineRepository: any RoutineRepository

    init(
        sessions: any SessionRepository,
        measurements: any MeasurementRepository,
        routines: any RoutineRepository
    ) {
        self.sessions = sessions
        self.measurements = measurements
        self.routineRepository = routines
        reload()
    }

    func reload() {
        do {
            runningSessionID = try sessions.runningSessionID()
            finished = try sessions.finishedSummaries()
            routines = try routineRepository.summaries()
        } catch {
            // Reading an on-device store only fails if the database is broken;
            // keep showing the last good data rather than an empty screen.
            assertionFailure("Loading workouts failed: \(error)")
        }
    }

    /// A routine edit never changes past workouts, so only the routines are read again.
    private func refreshRoutines() {
        do {
            routines = try routineRepository.summaries()
        } catch {
            assertionFailure("Loading routines failed: \(error)")
        }
    }

    /// Brings one session's line up to date after an edit, without reading every
    /// other session again: this runs after each logged set (NFR-4).
    private func refresh(sessionID: UUID) {
        do {
            runningSessionID = try sessions.runningSessionID()
            routines = try routineRepository.summaries()
            var lines = finished.filter { $0.id != sessionID }
            if let line = try sessions.summary(id: sessionID), line.endedAt != nil {
                let index = lines.firstIndex { $0.startedAt < line.startedAt } ?? lines.endIndex
                lines.insert(line, at: index)
            }
            if lines != finished { finished = lines }
        } catch {
            assertionFailure("Loading a workout failed: \(error)")
        }
    }

    /// FR-WL-1: a free session, with nothing pre-filled.
    func startSession() {
        perform { _ = try sessions.startSession(at: .now) }
    }

    /// FR-WL-1, FR-RT-3: a session with a copy of the routine's exercises.
    func startSession(routineID: UUID) {
        perform { _ = try sessions.startSession(fromRoutine: routineID, at: .now) }
    }

    /// FR-WL-3: a finished session typed in by hand. Returns its id to open it.
    func logPastSession(start: Date, end: Date) -> UUID? {
        var id: UUID?
        perform { id = try sessions.logPastSession(start: start, end: end, now: .now) }
        return id
    }

    /// FR-WL-9: the screen asks for confirmation first.
    func deleteSession(id: UUID) {
        perform { try sessions.deleteSession(id: id) }
    }

    // MARK: Routines (FR-RT-1)

    /// An empty routine, placed last. Returns its id to open it, or nil if it failed.
    func createRoutine(name: String) -> UUID? {
        var id: UUID?
        perform { id = try routineRepository.create(name: name, items: []) }
        return id
    }

    @discardableResult
    func renameRoutine(id: UUID, to name: String) -> Bool {
        perform { try routineRepository.rename(id: id, to: name) }
    }

    @discardableResult
    func duplicateRoutine(id: UUID, name: String) -> Bool {
        perform { try routineRepository.duplicate(id: id, name: name) }
    }

    /// The screen asks for confirmation first.
    func deleteRoutine(id: UUID) {
        perform { try routineRepository.delete(id: id) }
    }

    /// Saves `routineIDs` as the routines' new order.
    func moveRoutines(to routineIDs: [UUID]) {
        perform { try routineRepository.move(to: routineIDs) }
    }

    /// The editing state for one routine's screen.
    func makeRoutineEditor(routineID: UUID) -> RoutineEditor {
        RoutineEditor(
            routineID: routineID,
            routines: routineRepository,
            didChange: { [weak self] in self?.refreshRoutines() }
        )
    }

    // MARK: Sessions

    /// The editing state for one session's screen.
    func makeEditor(sessionID: UUID) -> SessionEditor {
        SessionEditor(
            sessionID: sessionID,
            sessions: sessions,
            measurements: measurements,
            routines: routineRepository,
            didChange: { [weak self] in self?.refresh(sessionID: sessionID) }
        )
    }

    /// Runs a change, shows any problem in an alert, then reloads.
    /// Returns false if the change was refused.
    @discardableResult
    private func perform(_ action: () throws -> Void) -> Bool {
        defer { reload() }
        do {
            try action()
            return true
        } catch {
            message = WorkoutMessage.text(for: error)
            return false
        }
    }
}

/// The text shown when a repository refuses a change.
enum WorkoutMessage {
    static func text(for error: Error) -> LocalizedStringResource {
        switch error as? RepositoryError {
        case .tooManyEntries:
            "A workout can hold up to \(SessionLimits.maxEntries) exercises."
        case .tooManySets:
            "A workout can hold up to \(SessionLimits.maxSets) sets."
        case .invalidSet:
            "Reps must be a whole number of 1 or more, and weight 0 or more."
        case .sessionAlreadyRunning:
            "A workout is already running. Finish it first."
        case .invalidTimes:
            "The end time must be after the start time, and not in the future."
        case .invalidCardio:
            "Check the cardio values: distance and pace must be more than 0, elevation 0 or more."
        case .invalidBodyWeight:
            "Body weight must be more than 0."
        case .invalidRoutineName:
            "Give the routine a name."
        case .tooManyRoutineItems:
            "A routine can hold up to \(RoutineRules.maxItems) exercises."
        case .invalidPlannedSetCount:
            "Planned sets must be between \(RoutineRules.plannedSetRange.lowerBound) and \(RoutineRules.plannedSetRange.upperBound)."
        case .emptySession:
            "This workout has no exercises, so it can't be saved."
        default:
            "The change could not be saved."
        }
    }
}

extension WorkoutStore {
    /// A store over in-memory sample data, for previews.
    static var preview: WorkoutStore {
        WorkoutStore(
            sessions: PreviewData.sessionRepository,
            measurements: PreviewData.measurementRepository,
            routines: PreviewData.routineRepository
        )
    }
}
