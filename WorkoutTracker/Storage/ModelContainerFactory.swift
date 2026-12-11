import SwiftData

/// Builds the app's database. `inMemory` is for tests and previews.
enum ModelContainerFactory {
    /// The schema version the app currently writes.
    typealias CurrentSchema = SchemaV1

    static func make(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: .none // NFR-1, NFR-2: data stays on this device.
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: WorkoutMigrationPlan.self,
            configurations: [configuration]
        )
    }
}
