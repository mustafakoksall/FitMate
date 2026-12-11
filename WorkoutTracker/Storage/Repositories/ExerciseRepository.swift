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
}
