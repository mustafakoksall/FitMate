import Foundation
import SwiftData

/// In-memory data for SwiftUI previews: the built-in library plus one logged
/// session, so lists show a Recent group. Never used by the running app.
enum PreviewData {
    static let container: ModelContainer = {
        do {
            let container = try ModelContainerFactory.make(inMemory: true)
            let context = container.mainContext
            try ExerciseSeeder.seedIfNeeded(context: context)
            let sessions = SwiftDataSessionRepository(context: context)
            let session = try sessions.create(startedAt: .now.addingTimeInterval(-86_400), endedAt: .now)
            let exercises = try SwiftDataExerciseRepository(context: context).all(includeHidden: false)
            for exercise in exercises.prefix(3) {
                try sessions.addEntry(to: session, exercise: exercise)
            }
            try SwiftDataRoutineRepository(context: context).create(
                name: "Push day",
                items: exercises.prefix(3).enumerated().map { (exerciseID: $1.id, plannedSetCount: $0 == 0 ? 3 : nil) }
            )
            return container
        } catch {
            fatalError("Preview data failed: \(error)")
        }
    }()

    static var exerciseRepository: any ExerciseRepository {
        SwiftDataExerciseRepository(context: container.mainContext)
    }

    static var sessionRepository: any SessionRepository {
        SwiftDataSessionRepository(context: container.mainContext)
    }

    static var measurementRepository: any MeasurementRepository {
        SwiftDataMeasurementRepository(context: container.mainContext)
    }

    static var routineRepository: any RoutineRepository {
        SwiftDataRoutineRepository(context: container.mainContext)
    }

    static var profileRepository: any ProfileRepository {
        SwiftDataProfileRepository(context: container.mainContext)
    }

    static var backupRepository: any BackupRepository {
        SwiftDataBackupRepository(context: container.mainContext)
    }
}
