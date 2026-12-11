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

    /// The editing state for one session's screen.
    func makeEditor(sessionID: UUID) -> SessionEditor {
        SessionEditor(
            sessionID: sessionID,
            sessions: sessions,
            measurements: measurements,
            routines: routineRepository,
            didChange: { [weak self] in self?.reload() }
        )
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            message = WorkoutMessage.text(for: error)
        }
        reload()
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
