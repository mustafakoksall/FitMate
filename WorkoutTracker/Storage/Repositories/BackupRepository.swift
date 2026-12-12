import Foundation
import SwiftData

/// Copies the whole database to and from a `BackupFile` (FR-SE-5, FR-SE-6).
///
/// When a model changes (new schema version, NFR-7), update both directions
/// here, the records in Domain/Backup/BackupFile.swift and BackupTests.
protocol BackupRepository {
    /// Every record in the database.
    func export(at date: Date) throws -> BackupFile
    /// Deletes every record and inserts the backup's records instead.
    /// The backup is checked first; if anything fails, nothing is changed.
    func replaceAll(with backup: BackupFile) throws
}

final class SwiftDataBackupRepository: BackupRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func export(at date: Date) throws -> BackupFile {
        // Each table sorted by id, so the same data always gives the same file.
        func all<T: PersistentModel>(_ type: T.Type, id: KeyPath<T, UUID>) throws -> [T] {
            try context.fetch(FetchDescriptor<T>()).sorted { $0[keyPath: id].uuidString < $1[keyPath: id].uuidString }
        }

        var backup = BackupFile(exportedAt: date)
        backup.muscles = try all(Muscle.self, id: \.id).map {
            MuscleRecord(id: $0.id, region: $0.regionRaw)
        }
        backup.exercises = try all(Exercise.self, id: \.id).map {
            ExerciseRecord(
                id: $0.id, name: $0.name, type: $0.typeRaw, equipment: $0.equipmentRaw,
                cardioActivity: $0.cardioActivityRaw, isBuiltIn: $0.isBuiltIn, isHidden: $0.isHidden
            )
        }
        backup.exerciseMuscles = try all(ExerciseMuscle.self, id: \.id).map {
            ExerciseMuscleRecord(id: $0.id, exerciseID: $0.exercise?.id, muscleID: $0.muscle?.id, role: $0.roleRaw)
        }
        backup.routines = try all(Routine.self, id: \.id).map {
            RoutineRecord(id: $0.id, name: $0.name, sortIndex: $0.sortIndex)
        }
        backup.routineItems = try all(RoutineItem.self, id: \.id).map {
            RoutineItemRecord(
                id: $0.id, routineID: $0.routine?.id, exerciseID: $0.exercise?.id,
                sortIndex: $0.sortIndex, plannedSetCount: $0.plannedSetCount
            )
        }
        backup.sessions = try all(Session.self, id: \.id).map {
            SessionRecord(id: $0.id, startedAt: $0.startedAt, endedAt: $0.endedAt)
        }
        backup.entries = try all(ExerciseEntry.self, id: \.id).map {
            EntryRecord(
                id: $0.id, sessionID: $0.session?.id, exerciseID: $0.exercise?.id, sortIndex: $0.sortIndex,
                durationSeconds: $0.durationSeconds, cardioStartedAt: $0.cardioStartedAt,
                distanceKm: $0.distanceKm, paceSecondsPerKm: $0.paceSecondsPerKm, elevationGainM: $0.elevationGainM
            )
        }
        backup.sets = try all(WorkoutSet.self, id: \.id).map {
            WorkoutSetRecord(id: $0.id, entryID: $0.entry?.id, sortIndex: $0.sortIndex, reps: $0.reps, weightKg: $0.weightKg)
        }
        backup.measurements = try all(Measurement.self, id: \.id).map {
            MeasurementRecord(
                id: $0.id, takenAt: $0.takenAt, weightKg: $0.weightKg, heightCm: $0.heightCm,
                neckCm: $0.neckCm, shouldersCm: $0.shouldersCm, chestCm: $0.chestCm,
                waistCm: $0.waistCm, hipsCm: $0.hipsCm,
                leftArmCm: $0.leftArmCm, rightArmCm: $0.rightArmCm,
                leftForearmCm: $0.leftForearmCm, rightForearmCm: $0.rightForearmCm,
                leftThighCm: $0.leftThighCm, rightThighCm: $0.rightThighCm,
                leftCalfCm: $0.leftCalfCm, rightCalfCm: $0.rightCalfCm
            )
        }
        backup.profile = try all(Profile.self, id: \.id).first.map {
            ProfileRecord(id: $0.id, heightCm: $0.heightCm, birthDate: $0.birthDate, sex: $0.sexRaw)
        }
        return backup
    }

    func replaceAll(with backup: BackupFile) throws {
        try backup.validate()
        do {
            try deleteEverything()
            try insert(backup)
            try context.save()
        } catch {
            // Undo the unsaved deletes and inserts, so the old data stays as it was.
            context.rollback()
            throw error
        }
    }

    // MARK: Private

    /// Deletes children before parents, so no cascade or inverse is left half done.
    private func deleteEverything() throws {
        func deleteAll<T: PersistentModel>(_ type: T.Type) throws {
            for model in try context.fetch(FetchDescriptor<T>()) {
                context.delete(model)
            }
        }
        try deleteAll(WorkoutSet.self)
        try deleteAll(ExerciseEntry.self)
        try deleteAll(Session.self)
        try deleteAll(RoutineItem.self)
        try deleteAll(Routine.self)
        try deleteAll(ExerciseMuscle.self)
        try deleteAll(Exercise.self)
        try deleteAll(Muscle.self)
        try deleteAll(Measurement.self)
        try deleteAll(Profile.self)
    }

    private func insert(_ backup: BackupFile) throws {
        var muscles: [UUID: Muscle] = [:]
        for record in backup.muscles {
            let muscle = Muscle(id: record.id, region: .chest)
            muscle.regionRaw = record.region
            context.insert(muscle)
            muscles[record.id] = muscle
        }

        var exercises: [UUID: Exercise] = [:]
        for record in backup.exercises {
            let exercise = Exercise(id: record.id, name: record.name, type: .freeWeight, equipment: .other)
            // Raw strings are copied as they are, so nothing is lost or changed.
            exercise.typeRaw = record.type
            exercise.equipmentRaw = record.equipment
            exercise.cardioActivityRaw = record.cardioActivity
            exercise.isBuiltIn = record.isBuiltIn
            exercise.isHidden = record.isHidden
            context.insert(exercise)
            exercises[record.id] = exercise
        }

        for record in backup.exerciseMuscles {
            let link = ExerciseMuscle(id: record.id, role: .primary)
            link.roleRaw = record.role
            context.insert(link)
            link.exercise = record.exerciseID.flatMap { exercises[$0] }
            link.muscle = record.muscleID.flatMap { muscles[$0] }
        }

        var routines: [UUID: Routine] = [:]
        for record in backup.routines {
            let routine = Routine(id: record.id, name: record.name, sortIndex: record.sortIndex)
            context.insert(routine)
            routines[record.id] = routine
        }

        for record in backup.routineItems {
            let item = RoutineItem(id: record.id, sortIndex: record.sortIndex, plannedSetCount: record.plannedSetCount)
            context.insert(item)
            item.routine = record.routineID.flatMap { routines[$0] }
            item.exercise = record.exerciseID.flatMap { exercises[$0] }
        }

        var sessions: [UUID: Session] = [:]
        for record in backup.sessions {
            let session = Session(id: record.id, startedAt: record.startedAt, endedAt: record.endedAt)
            context.insert(session)
            sessions[record.id] = session
        }

        var entries: [UUID: ExerciseEntry] = [:]
        for record in backup.entries {
            let entry = ExerciseEntry(id: record.id, sortIndex: record.sortIndex)
            entry.durationSeconds = record.durationSeconds
            entry.cardioStartedAt = record.cardioStartedAt
            entry.distanceKm = record.distanceKm
            entry.paceSecondsPerKm = record.paceSecondsPerKm
            entry.elevationGainM = record.elevationGainM
            context.insert(entry)
            entry.session = record.sessionID.flatMap { sessions[$0] }
            entry.exercise = record.exerciseID.flatMap { exercises[$0] }
            entries[record.id] = entry
        }

        for record in backup.sets {
            let set = WorkoutSet(id: record.id, sortIndex: record.sortIndex, reps: record.reps, weightKg: record.weightKg)
            context.insert(set)
            set.entry = record.entryID.flatMap { entries[$0] }
        }

        for record in backup.measurements {
            let m = Measurement(id: record.id, takenAt: record.takenAt)
            m.weightKg = record.weightKg
            m.heightCm = record.heightCm
            m.neckCm = record.neckCm
            m.shouldersCm = record.shouldersCm
            m.chestCm = record.chestCm
            m.waistCm = record.waistCm
            m.hipsCm = record.hipsCm
            m.leftArmCm = record.leftArmCm
            m.rightArmCm = record.rightArmCm
            m.leftForearmCm = record.leftForearmCm
            m.rightForearmCm = record.rightForearmCm
            m.leftThighCm = record.leftThighCm
            m.rightThighCm = record.rightThighCm
            m.leftCalfCm = record.leftCalfCm
            m.rightCalfCm = record.rightCalfCm
            context.insert(m)
        }

        if let record = backup.profile {
            let profile = Profile(id: record.id)
            profile.heightCm = record.heightCm
            profile.birthDate = record.birthDate
            profile.sexRaw = record.sex
            context.insert(profile)
        }
    }
}
