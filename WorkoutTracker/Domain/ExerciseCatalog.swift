import Foundation

// Domain layer: pure Swift. Describes the built-in exercise list shipped in
// Resources/exercises.json (FR-EX-3). Storage/ turns these into database rows.

/// One entry of the built-in exercise list.
nonisolated struct CatalogExercise: Codable, Equatable, Sendable {
    var name: String
    var type: ExerciseType
    var equipment: Equipment
    /// Set only for cardio exercises (FR-CA-1).
    var cardioActivity: CardioActivity?
    var primaryMuscles: [MuscleRegion]
    var secondaryMuscles: [MuscleRegion]
}

nonisolated enum ExerciseCatalog {
    static let resourceName = "exercises"

    /// Decodes the catalog. Fails if any type, equipment or muscle name is unknown.
    static func decode(_ data: Data) throws -> [CatalogExercise] {
        try JSONDecoder().decode([CatalogExercise].self, from: data)
    }

    /// Reads the catalog from the app bundle.
    static func load(from bundle: Bundle = .main) throws -> [CatalogExercise] {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json")
            ?? bundle.url(forResource: resourceName, withExtension: "json", subdirectory: "Resources")
        else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decode(Data(contentsOf: url))
    }
}
