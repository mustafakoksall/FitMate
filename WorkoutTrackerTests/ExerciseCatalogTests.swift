import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// Checks the built-in exercise list (Resources/exercises.json) and the first-launch seed.
@MainActor
struct ExerciseCatalogTests {
    private func rawEntries() throws -> [[String: Any]] {
        let url = try #require(
            Bundle.main.url(forResource: "exercises", withExtension: "json")
                ?? Bundle.main.url(forResource: "exercises", withExtension: "json", subdirectory: "Resources")
        )
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try #require(json as? [[String: Any]])
    }

    /// Every muscle name in the file must be one of the D-3 regions.
    @Test func everyMuscleNameIsAValidRegion() throws {
        let valid = Set(MuscleRegion.allCases.map(\.rawValue))
        for entry in try rawEntries() {
            let name = entry["name"] as? String ?? "?"
            let muscles = (entry["primaryMuscles"] as? [String] ?? [])
                + (entry["secondaryMuscles"] as? [String] ?? [])
            for muscle in muscles {
                #expect(valid.contains(muscle), "\(name): unknown muscle region \"\(muscle)\"")
            }
        }
    }

    @Test func catalogDecodesAndFollowsTheRules() throws {
        let catalog = try ExerciseCatalog.load()
        #expect((70...90).contains(catalog.count))
        #expect(Set(catalog.map(\.name)).count == catalog.count, "Exercise names must be unique")

        for exercise in catalog {
            if exercise.type == .cardio {
                // FR-EX-7: cardio works no muscle group.
                #expect(exercise.primaryMuscles.isEmpty && exercise.secondaryMuscles.isEmpty, "\(exercise.name)")
                #expect(exercise.cardioActivity != nil, "\(exercise.name)")
            } else {
                #expect(!exercise.primaryMuscles.isEmpty, "\(exercise.name) needs a primary muscle")
                #expect(exercise.cardioActivity == nil, "\(exercise.name)")
            }
        }
        // FR-CA-1: one built-in exercise per cardio activity.
        let activities = catalog.compactMap(\.cardioActivity)
        #expect(Set(activities) == Set(CardioActivity.allCases))
        #expect(activities.count == CardioActivity.allCases.count)
    }

    @Test func seedRunsOnlyOnce() throws {
        let container = try ModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let catalog = try ExerciseCatalog.load()

        let inserted = try ExerciseSeeder.seedIfNeeded(context: context, catalog: { catalog })
        #expect(inserted == catalog.count)
        #expect(try ExerciseSeeder.seedIfNeeded(context: context, catalog: { catalog }) == 0)

        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        #expect(exercises.count == catalog.count)
        #expect(exercises.allSatisfy { $0.isBuiltIn })
        #expect(try context.fetchCount(FetchDescriptor<Muscle>()) == MuscleRegion.allCases.count)

        let bench = try #require(exercises.first { $0.name == "Barbell Bench Press" })
        let primary = (bench.muscles ?? []).filter { $0.role == .primary }.compactMap { $0.muscle?.region }
        #expect(primary == [.chest])

        let running = try #require(exercises.first { $0.name == "Running" })
        #expect((running.muscles ?? []).isEmpty)
        #expect(running.cardioActivity == .running)
    }

    @Test func hidingABuiltInDoesNotReseed() throws {
        let container = try ModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let catalog = try ExerciseCatalog.load()
        try ExerciseSeeder.seedIfNeeded(context: context, catalog: { catalog })

        let repository = SwiftDataExerciseRepository(context: context)
        for exercise in try repository.all(includeHidden: false) {
            try repository.setHidden(exercise, true)
        }
        #expect(try ExerciseSeeder.seedIfNeeded(context: context, catalog: { catalog }) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == catalog.count)
    }
}
