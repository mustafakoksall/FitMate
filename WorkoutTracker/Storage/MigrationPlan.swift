import SwiftData

/// Numbered schema versions and the steps between them (NFR-7).
/// To change a model: add SchemaV2, append it to `schemas`, add a stage
/// (V1 → V2) to `stages`, move the typealiases in SchemaV1.swift to V2, and
/// update the backup export/import and its round-trip test.
enum WorkoutMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}
