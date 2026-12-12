/// Errors repositories raise for rules the spec enforces.
enum RepositoryError: Error, Equatable {
    /// FR-WL-4: at most 50 exercise entries per session.
    case tooManyEntries
    /// FR-WL-4: at most 100 sets per session.
    case tooManySets
    /// FR-WL-5: reps must be 1 or more, weight 0 or more.
    case invalidSet
    /// The record asked for does not exist.
    case notFound
    /// FR-EX-5: built-in exercises cannot be edited, only hidden.
    case builtInExercise
    /// FR-EX-6: a used exercise keeps its type, so logged history stays valid.
    case exerciseInUse
    /// The exercise draft has problems (see `ExerciseDraft.problems`).
    case invalidExercise
    /// FR-WL-1: only one session can run at a time.
    case sessionAlreadyRunning
    /// FR-WL-3: the end must come after the start, and not in the future.
    case invalidTimes
    /// FR-CA-3: a cardio value is out of range (see `CardioValues.problems`).
    case invalidCardio
    /// A body weight must be more than 0.
    case invalidBodyWeight
    /// A routine needs a name.
    case invalidRoutineName
    /// FR-RT-2: a routine holds at most as many exercises as one session (FR-WL-4).
    case tooManyRoutineItems
    /// FR-RT-2: a planned set count must be within `RoutineRules.plannedSetRange`.
    case invalidPlannedSetCount
    /// A session with no exercises is discarded, not finished.
    case emptySession
    /// FR-SE-4: a height must be within `ProfileRules.heightRangeCm`.
    case invalidHeight
    /// FR-BM-1: a measurement record is empty, dated in the future, or has a
    /// value out of range (see `MeasurementRules.problems`).
    case invalidMeasurement
}
