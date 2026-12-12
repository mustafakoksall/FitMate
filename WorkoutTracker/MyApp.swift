import SwiftUI
import SwiftData

@main struct MyApp: App {
    /// The on-device database, opened once at launch with the V1 schema and migration plan.
    private let container: ModelContainer
    /// Library state shared by the Library tab and every exercise picker.
    @State private var exerciseStore: ExerciseStore
    /// Workout tab state: the running session and past sessions.
    @State private var workoutStore: WorkoutStore
    /// Settings backup state; an import reloads the other stores.
    @State private var backupStore: BackupStore
    /// Units, language and theme (FR-SE-1 to FR-SE-3).
    @State private var settings: AppSettings
    /// The profile in Settings (FR-SE-4).
    @State private var profileStore: ProfileStore
    /// Body measurements and body fat (FR-BM-*).
    @State private var bodyStore: BodyStore
    /// The month calendar (FR-CL-*).
    @State private var calendarStore: CalendarStore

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
        let settings = AppSettings()
        let exerciseStore = ExerciseStore(
            repository: SwiftDataExerciseRepository(context: context),
            locale: settings.locale
        )
        let workoutStore = WorkoutStore(
            sessions: SwiftDataSessionRepository(context: context),
            measurements: SwiftDataMeasurementRepository(context: context),
            routines: SwiftDataRoutineRepository(context: context)
        )
        let profileStore = ProfileStore(repository: SwiftDataProfileRepository(context: context))
        let bodyStore = BodyStore(
            measurements: SwiftDataMeasurementRepository(context: context),
            profiles: SwiftDataProfileRepository(context: context),
            // A newest height recorded in Body is also the profile height (A-2).
            didChangeHeight: { profileStore.reload() }
        )
        let calendarStore = CalendarStore(
            sessions: SwiftDataSessionRepository(context: context),
            measurements: SwiftDataMeasurementRepository(context: context)
        )
        _settings = State(initialValue: settings)
        _exerciseStore = State(initialValue: exerciseStore)
        _workoutStore = State(initialValue: workoutStore)
        _profileStore = State(initialValue: profileStore)
        _bodyStore = State(initialValue: bodyStore)
        _calendarStore = State(initialValue: calendarStore)
        _backupStore = State(initialValue: BackupStore(
            repository: SwiftDataBackupRepository(context: context),
            didImport: {
                exerciseStore.reload()
                workoutStore.reload()
                profileStore.reload()
                bodyStore.reload()
                calendarStore.reload()
            }
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(exerciseStore)
                .environment(workoutStore)
                .environment(backupStore)
                .environment(profileStore)
                .environment(bodyStore)
                .environment(calendarStore)
                .appliesAppSettings()
                .environment(settings)
                // Built-in exercise names follow the language (FR-SE-2).
                .onChange(of: settings.language) { exerciseStore.setLocale(settings.locale) }
        }
        .modelContainer(container)

        #if os(macOS)
        // The standard Mac Settings window (⌘,).
        Settings {
            SettingsView()
                // Redraw the window title in a newly chosen language.
                .id(settings.language)
                .environment(backupStore)
                .environment(profileStore)
                .appliesAppSettings()
                .environment(settings)
        }
        #endif
    }
}
