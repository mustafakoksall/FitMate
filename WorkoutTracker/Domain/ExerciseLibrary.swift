import Foundation

// Domain layer: pure Swift. Rules for the exercise library and picker
// (FR-EX-3 to FR-EX-8). Screens work with these plain values, never with
// database rows, so the rules can be unit-tested without a database.

/// A read-only snapshot of one library exercise, as screens show it.
nonisolated struct ExerciseSummary: Identifiable, Hashable, Sendable {
    var id: UUID
    /// The name shown, already in the chosen language.
    var name: String
    /// Other names that search also finds, e.g. the English name of a
    /// built-in exercise shown in Turkish.
    var alternateNames: [String] = []
    var type: ExerciseType
    var equipment: Equipment
    var cardioActivity: CardioActivity?
    var primaryMuscles: [MuscleRegion]
    var secondaryMuscles: [MuscleRegion]
    var isBuiltIn: Bool
    var isHidden: Bool
    /// True if any logged session uses it; then it can only be hidden (FR-EX-6).
    var isUsed: Bool

    /// Only custom exercises can be edited (FR-EX-5).
    var canEdit: Bool { !isBuiltIn }
    /// Only unused custom exercises can be deleted (FR-EX-5, FR-EX-6).
    var canDelete: Bool { !isBuiltIn && !isUsed }

    func works(_ muscle: MuscleRegion) -> Bool {
        primaryMuscles.contains(muscle) || secondaryMuscles.contains(muscle)
    }
}

/// What the user typed and picked above an exercise list (FR-EX-4).
nonisolated struct ExerciseQuery: Equatable, Sendable {
    var searchText: String = ""
    var equipment: Equipment?
    /// `.cardio` is the Cardio filter (FR-EX-7).
    var type: ExerciseType?
    var muscle: MuscleRegion?
    var includeHidden: Bool = false

    /// True when any filter or search narrows the list.
    var isFiltering: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
            || equipment != nil || type != nil || muscle != nil
    }

    /// A tap on the body map (FR-EX-2); nil clears the muscle. The map lists weight
    /// exercises, so a Cardio filter is dropped: together they would match nothing (FR-EX-7).
    mutating func selectOnBodyMap(_ newMuscle: MuscleRegion?) {
        muscle = newMuscle
        if newMuscle != nil, type == .cardio { type = nil }
    }
}

/// One list as screens show it: the Recent group, then every match.
nonisolated struct ExerciseListContent: Equatable, Sendable {
    var recent: [ExerciseSummary]
    var all: [ExerciseSummary]
}

nonisolated enum ExerciseLibrary {
    /// FR-EX-8: the Recent group holds at most this many exercises.
    static let recentLimit = 10

    /// Does `exercise` pass every part of `query`?
    static func matches(_ exercise: ExerciseSummary, _ query: ExerciseQuery) -> Bool {
        if exercise.isHidden && !query.includeHidden { return false }
        if let equipment = query.equipment, exercise.equipment != equipment { return false }
        if let type = query.type, exercise.type != type { return false }
        // Cardio exercises have no muscles, so a muscle filter never shows them (FR-EX-7).
        if let muscle = query.muscle, !exercise.works(muscle) { return false }
        let search = query.searchText.trimmingCharacters(in: .whitespaces)
        // Ignores case and accents, so "press" finds "Bench Press" and "i" finds "İ".
        if !search.isEmpty,
           !([exercise.name] + exercise.alternateNames).contains(where: { $0.localizedStandardContains(search) }) {
            return false
        }
        return true
    }

    /// Filters and sorts by name; with a muscle filter, exercises where it is a
    /// primary muscle come first (FR-EX-2). `recentIDs` (newest first) builds the Recent group,
    /// which follows the same filters so it never shows an exercise the list hides.
    /// With a muscle filter it only holds primary matches: Recent is at the top
    /// (FR-EX-8), so a secondary one there would come before the primary ones.
    static func content(
        _ exercises: [ExerciseSummary],
        query: ExerciseQuery,
        recentIDs: [UUID]
    ) -> ExerciseListContent {
        let matching = exercises.filter { matches($0, query) }
        let byID = Dictionary(matching.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recent = recentIDs.compactMap { byID[$0] }
            .filter { exercise in query.muscle.map(exercise.primaryMuscles.contains) ?? true }
            .prefix(recentLimit)
        var all = matching.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        if let muscle = query.muscle {
            all = all.filter { $0.primaryMuscles.contains(muscle) }
                + all.filter { !$0.primaryMuscles.contains(muscle) }
        }
        return ExerciseListContent(recent: Array(recent), all: all)
    }

    /// FR-EX-8: the most recently logged exercises, newest first, each once.
    /// The order comes from session dates, so nothing extra is stored.
    static func recentExerciseIDs(
        from logs: [(exerciseID: UUID, date: Date)],
        limit: Int = recentLimit
    ) -> [UUID] {
        var seen = Set<UUID>()
        var result: [UUID] = []
        for log in logs.sorted(by: { $0.date > $1.date }) where seen.insert(log.exerciseID).inserted {
            result.append(log.exerciseID)
            if result.count == limit { break }
        }
        return result
    }
}

/// What the create/edit form collects for a custom exercise (FR-EX-3, FR-EX-5).
nonisolated struct ExerciseDraft: Equatable, Sendable {
    var name: String = ""
    var type: ExerciseType = .freeWeight
    var equipment: Equipment = .barbell
    var cardioActivity: CardioActivity?
    var primaryMuscles: Set<MuscleRegion> = []
    var secondaryMuscles: Set<MuscleRegion> = []

    enum Problem: Equatable, Sendable {
        case emptyName
        case duplicateName
        /// A weight exercise needs at least one primary muscle for the body map.
        case noPrimaryMuscle
        /// A cardio exercise needs its activity (FR-CA-1); pace display depends on it.
        case noCardioActivity
    }

    init() {}

    init(_ exercise: ExerciseSummary) {
        name = exercise.name
        type = exercise.type
        equipment = exercise.equipment
        cardioActivity = exercise.cardioActivity
        primaryMuscles = Set(exercise.primaryMuscles)
        secondaryMuscles = Set(exercise.secondaryMuscles)
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The draft as it will be saved: cardio keeps no muscles (FR-EX-7), weight keeps
    /// no activity, and a muscle marked both primary and secondary stays primary only.
    var normalized: ExerciseDraft {
        var draft = self
        draft.name = trimmedName
        if type.isWeight {
            draft.cardioActivity = nil
            draft.secondaryMuscles.subtract(primaryMuscles)
        } else {
            draft.primaryMuscles = []
            draft.secondaryMuscles = []
        }
        return draft
    }

    /// Problems that block saving. `otherNames` are the names of every other
    /// exercise, hidden ones included, so unhiding never creates a duplicate.
    func problems(otherNames: [String]) -> [Problem] {
        var problems: [Problem] = []
        let name = trimmedName
        if name.isEmpty {
            problems.append(.emptyName)
        } else if otherNames.contains(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) {
            problems.append(.duplicateName)
        }
        if type.isWeight && primaryMuscles.isEmpty { problems.append(.noPrimaryMuscle) }
        if !type.isWeight && cardioActivity == nil { problems.append(.noCardioActivity) }
        return problems
    }
}
