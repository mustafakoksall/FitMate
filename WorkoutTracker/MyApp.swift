import SwiftUI
import SwiftData

@main struct MyApp: App {
    /// The on-device database, opened once at launch with the V1 schema and migration plan.
    private let container: ModelContainer
    /// Library state shared by the Library tab and every exercise picker.
    @State private var exerciseStore: ExerciseStore
    /// Workout tab state: the running session and past sessions.
    @State private var workoutStore: WorkoutStore
    /// Settings backup state; an import reloads the other two stores.
    @State private var backupStore: BackupStore

    init() {
        let container: ModelContainer
        do {
            container = try ModelContainerFactory.make()
        } catch {
            fatalError("Could not open the database: \(error)")
        }
        // First launch only: load the built-in exercise library.
        do {
            try ExerciseSeeder.seedIfNeeded(context: container.mainContext)
        } catch {
            fatalError("Could not load the built-in exercises: \(error)")
        }
        self.container = container
        let context = container.mainContext
        let exerciseStore = ExerciseStore(
            repository: SwiftDataExerciseRepository(context: context)
        )
        let workoutStore = WorkoutStore(
            sessions: SwiftDataSessionRepository(context: context),
            measurements: SwiftDataMeasurementRepository(context: context),
            routines: SwiftDataRoutineRepository(context: context)
        )
        _exerciseStore = State(initialValue: exerciseStore)
        _workoutStore = State(initialValue: workoutStore)
        _backupStore = State(initialValue: BackupStore(
            repository: SwiftDataBackupRepository(context: context),
            didImport: {
                exerciseStore.reload()
                workoutStore.reload()
            }
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(exerciseStore)
                .environment(workoutStore)
                .environment(backupStore)
        }
        .modelContainer(container)

        #if os(macOS)
        // The standard Mac Settings window (⌘,).
        Settings {
            SettingsView()
                .environment(backupStore)
        }
        #endif
    }
}
