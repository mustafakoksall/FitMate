import Foundation
import SwiftData

// Version 1 of the database schema (spec section 5, NFR-7).
//
// Rules for every model here:
// - `id` is a random UUID, so backups can be merged and a later sync never collides.
// - Dates are Swift `Date` values: an absolute instant with no time zone, i.e. UTC.
//   They are shown in local time by the screens, and written as ISO 8601 UTC in backups.
// - Units are metric and named in the property (Kg, Km, Cm, M, Seconds) (FR-SE-1, 6.5).
// - Derived values (PR, e1RM, body fat) are never stored; Domain/ calculates them.
// - Every property has a default and relationships are optional, with no unique
//   constraints. That is what iCloud (CloudKit) sync requires, so sync stays possible.
// - SwiftData does not keep the order of to-many arrays, so ordered children
//   carry a `sortIndex` and the parent exposes an `ordered…` helper.
//
// Never edit these models once released: copy them into SchemaV2 and add a
// migration stage in WorkoutMigrationPlan instead.

enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            Exercise.self, Muscle.self, ExerciseMuscle.self,
            Routine.self, RoutineItem.self,
            Session.self, ExerciseEntry.self, WorkoutSet.self,
            Measurement.self, Profile.self,
        ]
    }

    // MARK: Exercise library

    /// A movement in the library (FR-EX-3). Hidden instead of deleted once used (FR-EX-6).
    @Model
    final class Exercise {
        var id: UUID = UUID()
        var name: String = ""
        var typeRaw: String = ExerciseType.freeWeight.rawValue
        var equipmentRaw: String = Equipment.other.rawValue
        /// Set only for cardio exercises.
        var cardioActivityRaw: String?
        var isBuiltIn: Bool = false
        var isHidden: Bool = false

        @Relationship(deleteRule: .cascade, inverse: \ExerciseMuscle.exercise)
        var muscles: [ExerciseMuscle]? = []
        @Relationship(inverse: \ExerciseEntry.exercise)
        var entries: [ExerciseEntry]? = []
        @Relationship(inverse: \RoutineItem.exercise)
        var routineItems: [RoutineItem]? = []

        init(
            id: UUID = UUID(),
            name: String,
            type: ExerciseType,
            equipment: Equipment,
            cardioActivity: CardioActivity? = nil,
            isBuiltIn: Bool = false
        ) {
            self.id = id
            self.name = name
            self.typeRaw = type.rawValue
            self.equipmentRaw = equipment.rawValue
            self.cardioActivityRaw = cardioActivity?.rawValue
            self.isBuiltIn = isBuiltIn
        }

        var type: ExerciseType {
            get { ExerciseType(rawValue: typeRaw) ?? .freeWeight }
            set { typeRaw = newValue.rawValue }
        }

        var equipment: Equipment {
            get { Equipment(rawValue: equipmentRaw) ?? .other }
            set { equipmentRaw = newValue.rawValue }
        }

        var cardioActivity: CardioActivity? {
            get { cardioActivityRaw.flatMap(CardioActivity.init(rawValue:)) }
            set { cardioActivityRaw = newValue?.rawValue }
        }
    }

    /// One body-map region (D-3). The label is localized by the screens from `region`.
    @Model
    final class Muscle {
        var id: UUID = UUID()
        var regionRaw: String = MuscleRegion.chest.rawValue

        @Relationship(deleteRule: .cascade, inverse: \ExerciseMuscle.muscle)
        var exercises: [ExerciseMuscle]? = []

        init(id: UUID = UUID(), region: MuscleRegion) {
            self.id = id
            self.regionRaw = region.rawValue
        }

        var region: MuscleRegion {
            get { MuscleRegion(rawValue: regionRaw) ?? .chest }
            set { regionRaw = newValue.rawValue }
        }
    }

    /// Link table: one exercise works many muscles, one muscle has many exercises.
    @Model
    final class ExerciseMuscle {
        var id: UUID = UUID()
        var roleRaw: String = MuscleRole.primary.rawValue
        var exercise: Exercise?
        var muscle: Muscle?

        init(id: UUID = UUID(), exercise: Exercise, muscle: Muscle, role: MuscleRole) {
            self.id = id
            self.exercise = exercise
            self.muscle = muscle
            self.roleRaw = role.rawValue
        }

        /// Backup import (FR-SE-6): a row whose links are set afterwards, and may stay empty.
        /// Initializers are not stored, so adding one does not change the schema.
        init(id: UUID, role: MuscleRole) {
            self.id = id
            self.roleRaw = role.rawValue
        }

        var role: MuscleRole {
            get { MuscleRole(rawValue: roleRaw) ?? .primary }
            set { roleRaw = newValue.rawValue }
        }
    }

    // MARK: Routines

    /// A reusable template: an ordered list of exercises (FR-RT-1, FR-RT-2).
    @Model
    final class Routine {
        var id: UUID = UUID()
        var name: String = ""
        var sortIndex: Int = 0

        @Relationship(deleteRule: .cascade, inverse: \RoutineItem.routine)
        var items: [RoutineItem]? = []

        init(id: UUID = UUID(), name: String, sortIndex: Int = 0) {
            self.id = id
            self.name = name
            self.sortIndex = sortIndex
        }

        var orderedItems: [RoutineItem] {
            (items ?? []).sorted { $0.sortIndex < $1.sortIndex }
        }
    }

    @Model
    final class RoutineItem {
        var id: UUID = UUID()
        var sortIndex: Int = 0
        var plannedSetCount: Int?
        var routine: Routine?
        var exercise: Exercise?

        init(id: UUID = UUID(), exercise: Exercise, sortIndex: Int, plannedSetCount: Int? = nil) {
            self.id = id
            self.exercise = exercise
            self.sortIndex = sortIndex
            self.plannedSetCount = plannedSetCount
        }

        /// Backup import (FR-SE-6): a row whose links are set afterwards, and may stay empty.
        /// Initializers are not stored, so adding one does not change the schema.
        init(id: UUID, sortIndex: Int, plannedSetCount: Int?) {
            self.id = id
            self.sortIndex = sortIndex
            self.plannedSetCount = plannedSetCount
        }
    }

    // MARK: Sessions

    /// One workout. `endedAt == nil` means it is still running (FR-WL-2, FR-WL-10).
    @Model
    final class Session {
        var id: UUID = UUID()
        var startedAt: Date = Date()
        var endedAt: Date?

        /// Deleting a session deletes its entries (and, through them, their sets).
        @Relationship(deleteRule: .cascade, inverse: \ExerciseEntry.session)
        var entries: [ExerciseEntry]? = []

        init(id: UUID = UUID(), startedAt: Date, endedAt: Date? = nil) {
            self.id = id
            self.startedAt = startedAt
            self.endedAt = endedAt
        }

        var orderedEntries: [ExerciseEntry] {
            (entries ?? []).sorted { $0.sortIndex < $1.sortIndex }
        }
    }

    /// One exercise performed in a session. Weight entries have sets;
    /// cardio entries use the optional cardio fields (FR-CA-2, FR-CA-3).
    @Model
    final class ExerciseEntry {
        var id: UUID = UUID()
        var sortIndex: Int = 0
        var session: Session?
        var exercise: Exercise?

        // Cardio only. All metric: seconds, kilometres, seconds per km, metres.
        var durationSeconds: Double?
        /// Start of the entry's own stopwatch while it runs (FR-CA-2).
        var cardioStartedAt: Date?
        var distanceKm: Double?
        var paceSecondsPerKm: Double?
        var elevationGainM: Double?

        /// Deleting an entry deletes its sets.
        @Relationship(deleteRule: .cascade, inverse: \WorkoutSet.entry)
        var sets: [WorkoutSet]? = []

        init(id: UUID = UUID(), exercise: Exercise, sortIndex: Int) {
            self.id = id
            self.exercise = exercise
            self.sortIndex = sortIndex
        }

        /// Backup import (FR-SE-6): a row whose links are set afterwards, and may stay empty.
        /// Initializers are not stored, so adding one does not change the schema.
        init(id: UUID, sortIndex: Int) {
            self.id = id
            self.sortIndex = sortIndex
        }

        var orderedSets: [WorkoutSet] {
            (sets ?? []).sorted { $0.sortIndex < $1.sortIndex }
        }
    }

    /// One weight row. For bodyweight exercises `weightKg` is the added weight only (FR-WL-6).
    @Model
    final class WorkoutSet {
        var id: UUID = UUID()
        var sortIndex: Int = 0
        var reps: Int = 1
        var weightKg: Double = 0
        var entry: ExerciseEntry?

        init(id: UUID = UUID(), sortIndex: Int, reps: Int, weightKg: Double) {
            self.id = id
            self.sortIndex = sortIndex
            self.reps = reps
            self.weightKg = weightKg
        }
    }

    // MARK: Body metrics and profile

    /// One timestamped body-metric record; any subset may be filled in (FR-BM-1, FR-BM-2).
    @Model
    final class Measurement {
        var id: UUID = UUID()
        var takenAt: Date = Date()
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

        init(id: UUID = UUID(), takenAt: Date) {
            self.id = id
            self.takenAt = takenAt
        }
    }

    /// The single user profile (FR-SE-4).
    @Model
    final class Profile {
        var id: UUID = UUID()
        var heightCm: Double?
        var birthDate: Date?
        var sexRaw: String?

        init(id: UUID = UUID()) {
            self.id = id
        }

        var sex: Sex? {
            get { sexRaw.flatMap(Sex.init(rawValue:)) }
            set { sexRaw = newValue?.rawValue }
        }
    }
}

// The rest of the app uses these names, so moving to SchemaV2 only changes this list.
typealias Exercise = SchemaV1.Exercise
typealias Muscle = SchemaV1.Muscle
typealias ExerciseMuscle = SchemaV1.ExerciseMuscle
typealias Routine = SchemaV1.Routine
typealias RoutineItem = SchemaV1.RoutineItem
typealias Session = SchemaV1.Session
typealias ExerciseEntry = SchemaV1.ExerciseEntry
typealias WorkoutSet = SchemaV1.WorkoutSet
typealias Measurement = SchemaV1.Measurement
typealias Profile = SchemaV1.Profile
