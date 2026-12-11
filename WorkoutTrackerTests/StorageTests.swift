import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// Storage tests run against an in-memory database built from SchemaV1 and the migration plan.
@MainActor
struct StorageTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        container = try ModelContainerFactory.make(inMemory: true)
        context = ModelContext(container)
    }

    private func makeExercises() throws -> (bench: Exercise, run: Exercise) {
        let exercises = SwiftDataExerciseRepository(context: context)
        let chest = Muscle(region: .chest)
        context.insert(chest)
        let bench = try exercises.create(
            name: "Bench Press", type: .freeWeight, equipment: .barbell,
            cardioActivity: nil, muscles: [(chest, .primary)]
        )
        let run = try exercises.create(
            name: "Running", type: .cardio, equipment: .other,
            cardioActivity: .running, muscles: []
        )
        return (bench, run)
    }

    @Test func savesAndReadsBackSessionWithEntriesAndSets() throws {
        let (bench, run) = try makeExercises()
        let sessions = SwiftDataSessionRepository(context: context)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(3600)

        let session = try sessions.create(startedAt: start, endedAt: end)
        let benchEntry = try sessions.addEntry(to: session, exercise: bench)
        try sessions.addSet(to: benchEntry, reps: 8, weightKg: 60)
        try sessions.addSet(to: benchEntry, reps: 6, weightKg: 70)
        try sessions.addSet(to: benchEntry, reps: 4, weightKg: 77.5)
        let runEntry = try sessions.addEntry(to: session, exercise: run)
        runEntry.durationSeconds = 1800
        runEntry.distanceKm = 5.2
        runEntry.paceSecondsPerKm = 346
        runEntry.elevationGainM = 40
        try sessions.save()
        let sessionID = session.id

        // Read back through a fresh context, so nothing comes from memory caches.
        let freshRepository = SwiftDataSessionRepository(context: ModelContext(container))
        let loaded = try #require(try freshRepository.fetch(id: sessionID))

        #expect(loaded.startedAt == start)
        #expect(loaded.endedAt == end)
        let entries = loaded.orderedEntries
        #expect(entries.map { $0.exercise?.name } == ["Bench Press", "Running"])

        let sets = entries[0].orderedSets
        #expect(sets.map(\.reps) == [8, 6, 4])
        #expect(sets.map(\.weightKg) == [60, 70, 77.5])
        #expect(entries[0].exercise?.muscles?.first?.muscle?.region == .chest)
        #expect(entries[0].exercise?.muscles?.first?.role == .primary)

        #expect(entries[1].orderedSets.isEmpty)
        #expect(entries[1].durationSeconds == 1800)
        #expect(entries[1].distanceKm == 5.2)
        #expect(entries[1].paceSecondsPerKm == 346)
        #expect(entries[1].elevationGainM == 40)
        #expect(entries[1].exercise?.cardioActivity == .running)
    }

    @Test func deletingSessionDeletesEntriesAndSets() throws {
        let (bench, _) = try makeExercises()
        let sessions = SwiftDataSessionRepository(context: context)
        let session = try sessions.create(startedAt: .now, endedAt: nil)
        let entry = try sessions.addEntry(to: session, exercise: bench)
        try sessions.addSet(to: entry, reps: 5, weightKg: 100)
        try sessions.addSet(to: entry, reps: 5, weightKg: 100)

        try sessions.delete(session)

        #expect(try context.fetchCount(FetchDescriptor<Session>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<ExerciseEntry>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WorkoutSet>()) == 0)
        // The library exercise itself stays.
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == 2)
    }

    @Test func usedExerciseIsHiddenNotDeleted() throws {
        let (bench, run) = try makeExercises()
        let exercises = SwiftDataExerciseRepository(context: context)
        let sessions = SwiftDataSessionRepository(context: context)
        let session = try sessions.create(startedAt: .now, endedAt: nil)
        try sessions.addEntry(to: session, exercise: bench)

        #expect(try exercises.delete(bench) == false)
        #expect(bench.isHidden)
        #expect(try exercises.all(includeHidden: false).map(\.name) == ["Running"])
        #expect(try exercises.all(includeHidden: true).count == 2)

        // An unused custom exercise really is deleted.
        #expect(try exercises.delete(run) == true)
        #expect(try exercises.all(includeHidden: true).map(\.name) == ["Bench Press"])
    }

    @Test func rejectsInvalidSets() throws {
        let (bench, _) = try makeExercises()
        let sessions = SwiftDataSessionRepository(context: context)
        let entry = try sessions.addEntry(to: try sessions.create(startedAt: .now, endedAt: nil), exercise: bench)

        #expect(throws: RepositoryError.invalidSet) { try sessions.addSet(to: entry, reps: 0, weightKg: 50) }
        #expect(throws: RepositoryError.invalidSet) { try sessions.addSet(to: entry, reps: 5, weightKg: -1) }
    }

    @Test func measurementKeepsLeftAndRightSeparate() throws {
        let measurements = SwiftDataMeasurementRepository(context: context)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let record = try measurements.create(takenAt: date)
        record.weightKg = 82.4
        record.leftArmCm = 36.5
        record.rightArmCm = 37.2
        try measurements.save()

        let fresh = SwiftDataMeasurementRepository(context: ModelContext(container))
        let loaded = try #require(try fresh.latestWithWeight(onOrBefore: date))
        #expect(loaded.leftArmCm == 36.5)
        #expect(loaded.rightArmCm == 37.2)
        #expect(loaded.leftCalfCm == nil)
        #expect(try fresh.latestWithWeight(onOrBefore: date.addingTimeInterval(-1)) == nil)
    }
}
