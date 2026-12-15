import Foundation
import SwiftData

/// Builds the app's database. `inMemory` is for tests and previews.
enum ModelContainerFactory {
    /// The schema version the app currently writes.
    typealias CurrentSchema = SchemaV1

    static func make(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        return try make(schema: schema, configuration: ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: .none // NFR-1, NFR-2: data stays on this device.
        ))
    }

    /// A database in a file of its own, apart from the user's data.
    static func make(at url: URL) throws -> ModelContainer {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        return try make(schema: schema, configuration: ModelConfiguration(
            schema: schema,
            url: url,
            cloudKitDatabase: .none
        ))
    }

    private static func make(schema: Schema, configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: schema,
            migrationPlan: WorkoutMigrationPlan.self,
            configurations: [configuration]
        )
    }
}
