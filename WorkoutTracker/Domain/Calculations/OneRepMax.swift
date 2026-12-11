/// How much an e1RM can be trusted, from the set's rep count (CALC-1).
nonisolated enum E1RMReliability: Equatable, Sendable {
    /// 1 to 12 reps: shown normally.
    case normal
    /// 13 to 20 reps: shown, marked "rough estimate".
    case roughEstimate
}

/// An estimated one-rep max and how reliable it is.
nonisolated struct E1RMEstimate: Equatable, Sendable {
    var valueKg: Double
    var reliability: E1RMReliability
}

/// Section 6.3: estimated one-rep max with the Epley formula.
nonisolated enum OneRepMax {
    /// Up to this many reps the estimate is shown normally.
    static let maxNormalReps = 12
    /// Up to this many reps it is shown as a rough estimate; above it there is no value.
    static let maxRoughReps = 20

    /// e1RM = L × (1 + r / 30). One rep gives L itself.
    /// Nil for reps below 1 or above 20, or a negative load (CALC-1).
    static func epley(loadKg: Double, reps: Int) -> E1RMEstimate? {
        guard (1...maxRoughReps).contains(reps), loadKg >= 0 else { return nil }
        let value = reps == 1 ? loadKg : loadKg * (1 + Double(reps) / 30)
        let reliability: E1RMReliability = reps <= maxNormalReps ? .normal : .roughEstimate
        return E1RMEstimate(valueKg: value, reliability: reliability)
    }

    /// The best e1RM among `sets` (one session's point in the e1RM chart).
    /// Sets above 20 reps are left out. The highest value wins, and keeps its
    /// reliability; on an exact tie a normal value beats a rough estimate.
    static func best(in sets: [LoggedSet]) -> E1RMEstimate? {
        sets
            .compactMap { epley(loadKg: $0.loadKg, reps: $0.reps) }
            .max { a, b in
                if a.valueKg != b.valueKg { return a.valueKg < b.valueKg }
                return a.reliability == .roughEstimate && b.reliability == .normal
            }
    }
}
