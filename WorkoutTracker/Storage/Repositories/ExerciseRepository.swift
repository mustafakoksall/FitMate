import Foundation
import SwiftData

/// Reads and writes library exercises. Views use this protocol, never SwiftData (NFR-8).
protocol ExerciseRepository {
    func all(includeHidden: Bool) throws -> [Exercise]
    @discardableResult
    func create(
        name: String,
        type: ExerciseType,
        equipment: Equipment,
        cardioActivity: CardioActivity?,
        muscles: [(Muscle, MuscleRole)]
    ) throws -> Exercise
    func save() throws
    func isUsed(_ exercise: Exercise) -> Bool
    /// Deletes an unused custom exercise. A built-in or used one is hidden
    /// instead (FR-EX-5, FR-EX-6). Returns true if it was really deleted.
    @discardableResult
    func delete(_ exercise: Exercise) throws -> Bool
    func setHidden(_ exercise: Exercise, _ hidden: Bool) throws
    func allMuscles() throws -> [Muscle]

    // Value-based API for screens (Features/ never touches database rows).

    /// Snapshots of every exercise, with `isUsed` filled in (FR-EX-6).
    func summaries(includeHidden: Bool) throws -> [ExerciseSummary]
    /// FR-EX-8: the most recently logged exercises, newest first.
    func recentExerciseIDs(limit: Int) throws -> [UUID]
    /// Creates a custom exercise from a valid draft (FR-EX-5).
    @discardableResult
    func create(_ draft: ExerciseDraft) throws -> UUID
    /// Edits a custom exercise. Built-in ones cannot be edited, and a used
    /// one keeps its type so its logged history stays valid (FR-EX-5, FR-EX-6).
    func update(id: UUID, with draft: ExerciseDraft) throws
    /// Same rules as `delete(_:)`. Returns true if it was really deleted.
    @discardableResult
    func delete(id: UUID) throws -> Bool
    func setHidden(id: UUID, _ hidden: Bool) throws
}

final class SwiftDataExerciseRepository: ExerciseRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func all(includeHidden: Bool) throws -> [Exercise] {
        let descriptor = FetchDescriptor<Exercise>(
            predicate: includeHidden ? nil : #Predicate { !$0.isHidden },
            sortBy: [SortDescriptor(\.name)]
        )
        return try context.fetch(descriptor)
    }

    @discardableResult
    func create(
        name: String,
        type: ExerciseType,
        equipment: Equipment,
        cardioActivity: CardioActivity? = nil,
        muscles: [(Muscle, MuscleRole)] = []
    ) throws -> Exercise {
        let exercise = Exercise(name: name, type: type, equipment: equipment, cardioActivity: cardioActivity)
        context.insert(exercise)
        // FR-EX-7: cardio exercises work no muscle group.
        if type.isWeight {
            for (muscle, role) in muscles {
                context.insert(ExerciseMuscle(exercise: exercise, muscle: muscle, role: role))
            }
        }
        try context.save()
        return exercise
    }

    func save() throws {
        try context.save()
    }

    func isUsed(_ exercise: Exercise) -> Bool {
        !(exercise.entries ?? []).isEmpty
    }

    @discardableResult
    func delete(_ exercise: Exercise) throws -> Bool {
        if exercise.isBuiltIn || isUsed(exercise) {
            exercise.isHidden = true
            try context.save()
            return false
        }
        context.delete(exercise)
        try context.save()
        return true
    }

    func setHidden(_ exercise: Exercise, _ hidden: Bool) throws {
        exercise.isHidden = hidden
        try context.save()
    }

    func allMuscles() throws -> [Muscle] {
        try context.fetch(FetchDescriptor<Muscle>(sortBy: [SortDescriptor(\.regionRaw)]))
    }

    // MARK: Value-based API

    func summaries(includeHidden: Bool) throws -> [ExerciseSummary] {
        try all(includeHidden: includeHidden).map { exercise in
            let links = exercise.muscles ?? []
            func regions(_ role: MuscleRole) -> [MuscleRegion] {
                links.filter { $0.role == role }.compactMap { $0.muscle?.region }
                    .sorted { $0.rawValue < $1.rawValue }
            }
            return ExerciseSummary(
                id: exercise.id,
                name: exercise.name,
                type: exercise.type,
                equipment: exercise.equipment,
                cardioActivity: exercise.cardioActivity,
                primaryMuscles: regions(.primary),
                secondaryMuscles: regions(.secondary),
                isBuiltIn: exercise.isBuiltIn,
                isHidden: exercise.isHidden,
                isUsed: try isLogged(exerciseID: exercise.id)
            )
        }
    }

    func recentExerciseIDs(limit: Int) throws -> [UUID] {
        // Newest entries first, a batch at a time: the last few sessions nearly
        // always hold enough exercises, so years of older entries are not read (NFR-4).
        var descriptor = FetchDescriptor<ExerciseEntry>(
            predicate: #Predicate { $0.session != nil && $0.exercise != nil },
            sortBy: [SortDescriptor(\.session?.startedAt, order: .reverse)]
        )
        descriptor.relationshipKeyPathsForPrefetching = [\.exercise, \.session]
        var batch = 100
        while true {
            descriptor.fetchLimit = batch
            let entries = try context.fetch(descriptor)
            let logs = entries.compactMap { entry -> (exerciseID: UUID, date: Date)? in
                guard let exerciseID = entry.exercise?.id, let date = entry.session?.startedAt else { return nil }
                return (exerciseID, date)
            }
            let recent = ExerciseLibrary.recentExerciseIDs(from: logs, limit: limit)
            if recent.count == limit || entries.count < batch { return recent }
            batch *= 4
        }
    }

    /// Whether any session holds this exercise, without reading its entries.
    private func isLogged(exerciseID: UUID) throws -> Bool {
        var descriptor = FetchDescriptor<ExerciseEntry>(predicate: #Predicate { $0.exercise?.id == exerciseID })
        descriptor.fetchLimit = 1
        return try context.fetchCount(descriptor) > 0
    }

    @discardableResult
    func create(_ draft: ExerciseDraft) throws -> UUID {
        let others = try all(includeHidden: true).map(\.name)
        guard draft.problems(otherNames: others).isEmpty else { throw RepositoryError.invalidExercise }
        let clean = draft.normalized
        let exercise = Exercise(
            name: clean.name, type: clean.type, equipment: clean.equipment,
            cardioActivity: clean.cardioActivity
        )
        context.insert(exercise)
        try link(exercise, to: clean)
        try context.save()
        return exercise.id
    }

    func update(id: UUID, with draft: ExerciseDraft) throws {
        let exercise = try find(id)
        guard !exercise.isBuiltIn else { throw RepositoryError.builtInExercise }
        if isUsed(exercise) && draft.type != exercise.type { throw RepositoryError.exerciseInUse }
        let others = try all(includeHidden: true).filter { $0.id != id }.map(\.name)
        guard draft.problems(otherNames: others).isEmpty else { throw RepositoryError.invalidExercise }
        let clean = draft.normalized
        exercise.name = clean.name
        exercise.type = clean.type
        exercise.equipment = clean.equipment
        exercise.cardioActivity = clean.cardioActivity
        for old in exercise.muscles ?? [] {
            context.delete(old)
        }
        exercise.muscles = []
        try link(exercise, to: clean)
        try context.save()
    }

    @discardableResult
    func delete(id: UUID) throws -> Bool {
        try delete(find(id))
    }

    func setHidden(id: UUID, _ hidden: Bool) throws {
        try setHidden(find(id), hidden)
    }

    private func find(_ id: UUID) throws -> Exercise {
        var descriptor = FetchDescriptor<Exercise>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let exercise = try context.fetch(descriptor).first else { throw RepositoryError.notFound }
        return exercise
    }

    /// Adds the draft's muscle links. Creates a missing Muscle row, so this never fails silently.
    private func link(_ exercise: Exercise, to draft: ExerciseDraft) throws {
        guard draft.type.isWeight else { return } // FR-EX-7
        var byRegion: [MuscleRegion: Muscle] = [:]
        for muscle in try allMuscles() where byRegion[muscle.region] == nil {
            byRegion[muscle.region] = muscle
        }
        func muscle(_ region: MuscleRegion) -> Muscle {
            if let existing = byRegion[region] { return existing }
            let created = Muscle(region: region)
            context.insert(created)
            byRegion[region] = created
            return created
        }
        for region in draft.primaryMuscles.sorted(by: { $0.rawValue < $1.rawValue }) {
            context.insert(ExerciseMuscle(exercise: exercise, muscle: muscle(region), role: .primary))
        }
        for region in draft.secondaryMuscles.sorted(by: { $0.rawValue < $1.rawValue }) {
            context.insert(ExerciseMuscle(exercise: exercise, muscle: muscle(region), role: .secondary))
        }
    }
}
