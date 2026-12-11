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
}
