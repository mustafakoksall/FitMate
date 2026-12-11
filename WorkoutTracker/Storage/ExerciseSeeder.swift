import Foundation
import SwiftData

/// Fills an empty database with the muscle regions (D-3) and the built-in
/// exercises from Resources/exercises.json, once, on first launch.
///
/// "First launch" is detected from the data itself: built-in exercises can be
/// hidden but never deleted (FR-EX-5), so if any exist the seed already ran.
/// No extra flag has to be stored.
enum ExerciseSeeder {
    /// Seeds if needed. Returns the number of exercises inserted (0 if already seeded).
    @discardableResult
    static func seedIfNeeded(context: ModelContext, catalog: () throws -> [CatalogExercise]) throws -> Int {
        let builtIn = FetchDescriptor<Exercise>(predicate: #Predicate { $0.isBuiltIn })
        guard try context.fetchCount(builtIn) == 0 else { return 0 }

        let muscles = try ensureMuscles(context: context)
        let entries = try catalog()
        for entry in entries {
            let exercise = Exercise(
                name: entry.name,
                type: entry.type,
                equipment: entry.equipment,
                cardioActivity: entry.cardioActivity,
                isBuiltIn: true
            )
            context.insert(exercise)
            // FR-EX-7: cardio exercises work no muscle group.
            guard entry.type.isWeight else { continue }
            for region in entry.primaryMuscles {
                if let muscle = muscles[region] {
                    context.insert(ExerciseMuscle(exercise: exercise, muscle: muscle, role: .primary))
                }
            }
            for region in entry.secondaryMuscles {
                if let muscle = muscles[region] {
                    context.insert(ExerciseMuscle(exercise: exercise, muscle: muscle, role: .secondary))
                }
            }
        }
        try context.save()
        return entries.count
    }

    /// Seeds from the app bundle's exercises.json.
    @discardableResult
    static func seedIfNeeded(context: ModelContext) throws -> Int {
        try seedIfNeeded(context: context, catalog: { try ExerciseCatalog.load() })
    }

    /// Makes sure there is exactly one Muscle row per region, creating missing ones.
    private static func ensureMuscles(context: ModelContext) throws -> [MuscleRegion: Muscle] {
        var byRegion: [MuscleRegion: Muscle] = [:]
        for muscle in try context.fetch(FetchDescriptor<Muscle>()) where byRegion[muscle.region] == nil {
            byRegion[muscle.region] = muscle
        }
        for region in MuscleRegion.allCases where byRegion[region] == nil {
            let muscle = Muscle(region: region)
            context.insert(muscle)
            byRegion[region] = muscle
        }
        return byRegion
    }
}
