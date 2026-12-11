import SwiftUI
import SwiftData

@main struct MyApp: App {
    /// The on-device database, opened once at launch with the V1 schema and migration plan.
    private let container: ModelContainer

    init() {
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
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(container)
    }
}
