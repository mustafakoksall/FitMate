import SwiftUI

/// The state of every screen, over one database. Opening another database
/// (the debug sample data) means making a new set of stores.
final class AppStores: Identifiable {
    /// Library state shared by the Library tab and every exercise picker.
    let exercises: ExerciseStore
    /// Workout tab state: the running session and past sessions.
    let workouts: WorkoutStore
    /// Settings backup state; an import reloads the other stores.
    let backups: BackupStore
    /// The profile in Settings (FR-SE-4).
    let profile: ProfileStore
    /// Body measurements and body fat (FR-BM-*).
    let body: BodyStore
    /// The month calendar (FR-CL-*).
    let calendar: CalendarStore
    /// The charts (FR-ST-*).
    let stats: StatsStore
    let database: AppDatabase

    /// - Parameter backupDefaults: where the last backup date is kept.
    init(database: AppDatabase, locale: Locale, backupDefaults: UserDefaults = .standard) {
        self.database = database
        let exercises = ExerciseStore(repository: database.exercises, locale: locale)
        let workouts = WorkoutStore(
            sessions: database.sessions, measurements: database.measurements, routines: database.routines
        )
        let profile = ProfileStore(repository: database.profiles)
        let body = BodyStore(
            measurements: database.measurements,
            profiles: database.profiles,
            // A newest height recorded in Body is also the profile height (A-2).
            didChangeHeight: { profile.reload() }
        )
        let calendar = CalendarStore(sessions: database.sessions, measurements: database.measurements)
        let stats = StatsStore(
            sessions: database.sessions, measurements: database.measurements, profiles: database.profiles
        )
        self.exercises = exercises
        self.workouts = workouts
        self.profile = profile
        self.body = body
        self.calendar = calendar
        self.stats = stats
        backups = BackupStore(repository: database.backups, defaults: backupDefaults, didImport: {
            exercises.reload()
            workouts.reload()
            profile.reload()
            body.reload()
            calendar.reload()
            stats.reload()
        })
    }
}

extension View {
    /// Gives every screen inside its stores.
    func environment(_ stores: AppStores) -> some View {
        environment(stores.exercises)
            .environment(stores.workouts)
            .environment(stores.backups)
            .environment(stores.profile)
            .environment(stores.body)
            .environment(stores.calendar)
            .environment(stores.stats)
    }
}
