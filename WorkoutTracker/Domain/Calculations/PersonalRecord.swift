import Foundation

/// One logged set with its effective load already worked out (section 6.1).
nonisolated struct LoggedSet: Equatable, Sendable {
    var id: UUID
    /// Start of the session the set belongs to.
    var sessionStart: Date
    /// Order of the set inside its session (entry order, then set order).
    var position: Int
    var reps: Int
    var loadKg: Double

    /// True if this set was logged before `other`.
    func isEarlier(than other: LoggedSet) -> Bool {
        (sessionStart, position) < (other.sessionStart, other.position)
    }
}

/// Section 6.2: max weight PR, always computed from the sets, never stored.
nonisolated enum PersonalRecord {
    /// The set with the highest effective load. Reps don't matter.
    /// On a tie, the earliest set keeps the PR.
    static func maxWeight(in sets: [LoggedSet]) -> LoggedSet? {
        sets.min { a, b in
            if a.loadKg != b.loadKg { return a.loadKg > b.loadKg }
            return a.isEarlier(than: b)
        }
    }

    /// FR-WL-8: a new set is a PR only if it is strictly heavier than every
    /// earlier set. The first set ever logged for an exercise is a PR.
    static func isNewPR(loadKg: Double, previous: [LoggedSet]) -> Bool {
        guard let record = maxWeight(in: previous) else { return true }
        return loadKg > record.loadKg
    }
}
