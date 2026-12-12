import Foundation

// Domain layer: pure Swift (no SwiftUI or SwiftData imports).
//
// The full JSON backup (FR-SE-5, FR-SE-6). It mirrors the data model in
// spec section 5 as flat tables: every record keeps its UUID, and links are
// stored as the UUID of the other record. That keeps the file readable and
// lets a future version merge backups by id.
//
// Units are metric and named in each field, like the database (FR-SE-1).
// Dates are ISO 8601 in UTC with milliseconds (see `BackupCoding`).
// Derived values (PR, e1RM, body fat) are never written; they are recalculated.

/// One complete backup file.
nonisolated struct BackupFile: Codable, Equatable, Sendable {
    /// Bump this whenever the file layout changes, together with a new schema
    /// version (NFR-7), and teach `BackupCoding.decode` to read the older layout.
    static let currentFormatVersion = 1
    /// Marks the file as ours, so a random JSON file is refused with a clear message.
    static let appIdentifier = "WorkoutTracker"

    var app: String = BackupFile.appIdentifier
    var formatVersion: Int = BackupFile.currentFormatVersion
    var exportedAt: Date

    var muscles: [MuscleRecord] = []
    var exercises: [ExerciseRecord] = []
    var exerciseMuscles: [ExerciseMuscleRecord] = []
    var routines: [RoutineRecord] = []
    var routineItems: [RoutineItemRecord] = []
    var sessions: [SessionRecord] = []
    var entries: [EntryRecord] = []
    var sets: [WorkoutSetRecord] = []
    var measurements: [MeasurementRecord] = []
    var profile: ProfileRecord?

    /// The same data with a different export time; used to compare two backups.
    func withExportedAt(_ date: Date) -> BackupFile {
        var copy = self
        copy.exportedAt = date
        return copy
    }
}

nonisolated struct MuscleRecord: Codable, Equatable, Sendable {
    var id: UUID
    var region: String
}

nonisolated struct ExerciseRecord: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var type: String
    var equipment: String
    var cardioActivity: String?
    var isBuiltIn: Bool
    var isHidden: Bool
}

nonisolated struct ExerciseMuscleRecord: Codable, Equatable, Sendable {
    var id: UUID
    var exerciseID: UUID?
    var muscleID: UUID?
    var role: String
}

nonisolated struct RoutineRecord: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var sortIndex: Int
}

nonisolated struct RoutineItemRecord: Codable, Equatable, Sendable {
    var id: UUID
    var routineID: UUID?
    var exerciseID: UUID?
    var sortIndex: Int
    var plannedSetCount: Int?
}

nonisolated struct SessionRecord: Codable, Equatable, Sendable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date?
}

nonisolated struct EntryRecord: Codable, Equatable, Sendable {
    var id: UUID
    var sessionID: UUID?
    var exerciseID: UUID?
    var sortIndex: Int
    var durationSeconds: Double?
    var cardioStartedAt: Date?
    var distanceKm: Double?
    var paceSecondsPerKm: Double?
    var elevationGainM: Double?
}

/// One weight set.
nonisolated struct WorkoutSetRecord: Codable, Equatable, Sendable {
    var id: UUID
    var entryID: UUID?
    var sortIndex: Int
    var reps: Int
    var weightKg: Double
}

nonisolated struct MeasurementRecord: Codable, Equatable, Sendable {
    var id: UUID
    var takenAt: Date
    var weightKg: Double?
    var heightCm: Double?
    var neckCm: Double?
    var shouldersCm: Double?
    var chestCm: Double?
    var waistCm: Double?
    var hipsCm: Double?
    var leftArmCm: Double?
    var rightArmCm: Double?
    var leftForearmCm: Double?
    var rightForearmCm: Double?
    var leftThighCm: Double?
    var rightThighCm: Double?
    var leftCalfCm: Double?
    var rightCalfCm: Double?
}

nonisolated struct ProfileRecord: Codable, Equatable, Sendable {
    var id: UUID
    var heightCm: Double?
    var birthDate: Date?
    var sex: String?
}

/// Why a file cannot be imported. Nothing is changed when one of these is thrown.
nonisolated enum BackupError: Error, Equatable {
    /// Not JSON, or not shaped like a backup.
    case unreadable
    /// JSON, but not made by this app.
    case notABackup
    /// Made by a newer version of the app than this one.
    case newerVersion(Int)
    /// A link points at a record that is not in the file, or an id appears twice.
    case brokenReferences
}

extension BackupFile {
    /// Checks the file is self-consistent before anything is replaced:
    /// every id is unique per table and every link points at a record in the file.
    nonisolated func validate() throws {
        func unique(_ ids: [UUID]) -> Set<UUID>? {
            let set = Set(ids)
            return set.count == ids.count ? set : nil
        }
        guard
            let muscleIDs = unique(muscles.map(\.id)),
            let exerciseIDs = unique(exercises.map(\.id)),
            unique(exerciseMuscles.map(\.id)) != nil,
            let routineIDs = unique(routines.map(\.id)),
            unique(routineItems.map(\.id)) != nil,
            let sessionIDs = unique(sessions.map(\.id)),
            let entryIDs = unique(entries.map(\.id)),
            unique(sets.map(\.id)) != nil,
            unique(measurements.map(\.id)) != nil
        else { throw BackupError.brokenReferences }

        func linked(_ id: UUID?, in ids: Set<UUID>) -> Bool { id.map(ids.contains) ?? true }
        let linksOK =
            exerciseMuscles.allSatisfy { linked($0.exerciseID, in: exerciseIDs) && linked($0.muscleID, in: muscleIDs) }
            && routineItems.allSatisfy { linked($0.routineID, in: routineIDs) && linked($0.exerciseID, in: exerciseIDs) }
            && entries.allSatisfy { linked($0.sessionID, in: sessionIDs) && linked($0.exerciseID, in: exerciseIDs) }
            && sets.allSatisfy { linked($0.entryID, in: entryIDs) }
        guard linksOK else { throw BackupError.brokenReferences }
    }
}
