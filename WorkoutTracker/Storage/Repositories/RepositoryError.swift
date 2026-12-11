/// Errors repositories raise for rules the spec enforces.
enum RepositoryError: Error, Equatable {
    /// FR-WL-4: at most 50 exercise entries per session.
    case tooManyEntries
    /// FR-WL-4: at most 100 sets per session.
    case tooManySets
    /// FR-WL-5: reps must be 1 or more, weight 0 or more.
    case invalidSet
}
