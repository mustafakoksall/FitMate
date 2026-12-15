import Foundation
import SwiftData

/// One open database and the repositories that read and write it. Screens get
/// their data only through these repositories, so pointing the app at another
/// database means handing out another `AppDatabase`.
final class AppDatabase {
    enum Kind { case personal, sample }

    let kind: Kind
    /// Kept for as long as the database is in use: its context needs it.
    let container: ModelContainer

    let exercises: any ExerciseRepository
    let sessions: any SessionRepository
    let measurements: any MeasurementRepository
    let routines: any RoutineRepository
    let profiles: any ProfileRepository
    let backups: any BackupRepository

    init(kind: Kind, container: ModelContainer) {
        self.kind = kind
        self.container = container
        let context = container.mainContext
        exercises = SwiftDataExerciseRepository(context: context)
        sessions = SwiftDataSessionRepository(context: context)
        measurements = SwiftDataMeasurementRepository(context: context)
        routines = SwiftDataRoutineRepository(context: context)
        profiles = SwiftDataProfileRepository(context: context)
        backups = SwiftDataBackupRepository(context: context)
    }

    /// The user's own data, with the built-in exercises loaded on first launch.
    static func personal() throws -> AppDatabase {
        let container = try ModelContainerFactory.make()
        try ExerciseSeeder.seedIfNeeded(context: container.mainContext)
        return AppDatabase(kind: .personal, container: container)
    }
}
