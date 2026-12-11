import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// The session repository's value-based API, used by the Workout screens,
/// against an in-memory database (FR-WL-*, FR-CA-*, NFR-3).
@MainActor
struct SessionStorageTests {
    let container: ModelContainer
    let context: ModelContext
    let sessions: SwiftDataSessionRepository
    let bench: Exercise
    let pullUp: Exercise
    let run: Exercise

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    /// "Now" for the tests, after every session they log.
    private var later: Date { t0.addingTimeInterval(30 * 86_400) }

    init() throws {
        container = try ModelContainerFactory.make(inMemory: true)
        context = ModelContext(container)
        sessions = SwiftDataSessionRepository(context: context)
        let exercises = SwiftDataExerciseRepository(context: context)
        let chest = Muscle(region: .chest)
        let lats = Muscle(region: .lats)
        context.insert(chest)
        context.insert(lats)
        bench = try exercises.create(name: "Bench Press", type: .freeWeight, equipment: .barbell,
                                     cardioActivity: nil, muscles: [(chest, .primary)])
        pullUp = try exercises.create(name: "Pull-up", type: .bodyweight, equipment: .bodyweight,
                                      cardioActivity: nil, muscles: [(lats, .primary)])
        run = try exercises.create(name: "Running", type: .cardio, equipment: .other,
                                   cardioActivity: .running, muscles: [])
    }

    /// A repository over a brand-new context, so nothing comes from memory caches.
    private func fresh() -> SwiftDataSessionRepository {
        SwiftDataSessionRepository(context: ModelContext(container))
    }

    @Test func runningSessionIsFoundAgainAfterRestart() throws {
        // FR-WL-10, NFR-3: everything is saved as it happens, not on Finish.
        let id = try sessions.startSession(at: t0)
        let entryID = try sessions.addEntry(sessionID: id, exerciseID: bench.id)
        try sessions.addSet(entryID: entryID, reps: 8, weightKg: 60)

        let reopened = fresh()
        #expect(try reopened.runningSessionID() == id)
        let detail = try #require(try reopened.detail(id: id))
        #expect(detail.isRunning)
        #expect(detail.startedAt == t0)
        #expect(detail.entries.first?.sets.map(\.values) == [SetValues(reps: 8, weightKg: 60)])
    }

    @Test func onlyOneSessionRunsAtATime() throws {
        _ = try sessions.startSession(at: t0)
        #expect(throws: RepositoryError.sessionAlreadyRunning) { try sessions.startSession(at: t0) }
    }

    @Test func finishEndsSessionAndStopsCardioStopwatch() throws {
        let id = try sessions.startSession(at: t0)
        let runID = try sessions.addEntry(sessionID: id, exerciseID: run.id)
        try sessions.startCardioStopwatch(entryID: runID, at: t0.addingTimeInterval(60))
        try sessions.finish(sessionID: id, at: t0.addingTimeInterval(60 + 1800))

        let detail = try #require(try fresh().detail(id: id))
        #expect(detail.endedAt == t0.addingTimeInterval(1860))
        #expect(detail.entries[0].cardioStartedAt == nil)
        #expect(detail.entries[0].cardio.durationSeconds == 1800)
        #expect(try fresh().runningSessionID() == nil)
        #expect(try fresh().finishedSummaries().map(\.id) == [id])
    }

    @Test func emptySessionIsDiscardedNotFinished() throws {
        // Finishing a session with no exercises is refused; the screen deletes it instead.
        let id = try sessions.startSession(at: t0)
        #expect(try #require(try sessions.detail(id: id)).isEmpty)
        #expect(throws: RepositoryError.emptySession) {
            try sessions.finish(sessionID: id, at: t0.addingTimeInterval(600))
        }
        #expect(try fresh().runningSessionID() == id)

        try sessions.deleteSession(id: id)
        #expect(try fresh().detail(id: id) == nil)
        #expect(try fresh().runningSessionID() == nil)
        #expect(try fresh().finishedSummaries().isEmpty)

        // One exercise, even with no sets yet, is enough to finish.
        let next = try sessions.startSession(at: t0)
        try sessions.addEntry(sessionID: next, exerciseID: bench.id)
        #expect(try #require(try sessions.detail(id: next)).isEmpty == false)
        try sessions.finish(sessionID: next, at: t0.addingTimeInterval(600))
        #expect(try fresh().finishedSummaries().map(\.id) == [next])
    }

    @Test func cardioStopwatchAddsToStoredDuration() throws {
        // FR-CA-2: stop, then start again, keeps counting from the stored duration.
        let id = try sessions.startSession(at: t0)
        let runID = try sessions.addEntry(sessionID: id, exerciseID: run.id)
        try sessions.startCardioStopwatch(entryID: runID, at: t0)
        try sessions.stopCardioStopwatch(entryID: runID, at: t0.addingTimeInterval(600))
        try sessions.startCardioStopwatch(entryID: runID, at: t0.addingTimeInterval(900))
        try sessions.stopCardioStopwatch(entryID: runID, at: t0.addingTimeInterval(1200))
        #expect(try fresh().detail(id: id)?.entries[0].cardio.durationSeconds == 900)
    }

    @Test func cardioValuesAreSavedAndChecked() throws {
        // FR-CA-3: distance, pace and elevation gain typed by hand, stored metric.
        let id = try sessions.startSession(at: t0)
        let runID = try sessions.addEntry(sessionID: id, exerciseID: run.id)
        #expect(try sessions.detail(id: id)?.entries[0].isMissingDistance == true)

        let values = CardioValues(durationSeconds: 1800, distanceKm: 5.2, paceSecondsPerKm: 346, elevationGainM: 40)
        try sessions.updateCardio(entryID: runID, values)
        let entry = try #require(try fresh().detail(id: id)?.entries[0])
        #expect(entry.cardio == values)
        #expect(!entry.isMissingDistance)

        #expect(throws: RepositoryError.invalidCardio) {
            try sessions.updateCardio(entryID: runID, CardioValues(distanceKm: 0))
        }
    }

    @Test func entriesCanBeReordered() throws {
        // FR-WL-4
        let id = try sessions.startSession(at: t0)
        let a = try sessions.addEntry(sessionID: id, exerciseID: bench.id)
        let b = try sessions.addEntry(sessionID: id, exerciseID: pullUp.id)
        let c = try sessions.addEntry(sessionID: id, exerciseID: run.id)

        try sessions.moveEntries(sessionID: id, to: [c, a, b])
        #expect(try fresh().detail(id: id)?.entries.map(\.id) == [c, a, b])

        // A list that is not the same entries is refused.
        #expect(throws: RepositoryError.notFound) { try sessions.moveEntries(sessionID: id, to: [a, b]) }
    }

    @Test func limitsOf50EntriesAnd100Sets() throws {
        // FR-WL-4
        let id = try sessions.startSession(at: t0)
        var entryIDs: [UUID] = []
        for _ in 0..<SessionLimits.maxEntries {
            entryIDs.append(try sessions.addEntry(sessionID: id, exerciseID: bench.id))
        }
        #expect(throws: RepositoryError.tooManyEntries) { try sessions.addEntry(sessionID: id, exerciseID: bench.id) }

        for index in 0..<SessionLimits.maxSets {
            try sessions.addSet(entryID: entryIDs[index % entryIDs.count], reps: 5, weightKg: 50)
        }
        #expect(throws: RepositoryError.tooManySets) { try sessions.addSet(entryID: entryIDs[0], reps: 5, weightKg: 50) }
    }

    @Test func setsCanBeEditedWithinTheRules() throws {
        // FR-WL-5, FR-WL-9
        let id = try sessions.logPastSession(start: t0, end: t0.addingTimeInterval(3600), now: later)
        let entryID = try sessions.addEntry(sessionID: id, exerciseID: bench.id)
        let setID = try sessions.addSet(entryID: entryID, reps: 8, weightKg: 60)

        try sessions.updateSet(id: setID, reps: 10, weightKg: 62.5)
        #expect(try fresh().detail(id: id)?.entries[0].sets.map(\.values) == [SetValues(reps: 10, weightKg: 62.5)])
        #expect(throws: RepositoryError.invalidSet) { try sessions.updateSet(id: setID, reps: 0, weightKg: 60) }
        #expect(throws: RepositoryError.invalidSet) { try sessions.updateSet(id: setID, reps: 5, weightKg: -1) }

        try sessions.deleteSet(id: setID)
        #expect(try fresh().detail(id: id)?.entries[0].sets.isEmpty == true)
    }

    @Test func pastSessionTimesCanBeEnteredAndEdited() throws {
        // FR-WL-3
        let now = t0.addingTimeInterval(86_400)
        let id = try sessions.logPastSession(start: t0, end: t0.addingTimeInterval(3600), now: now)
        try sessions.setTimes(sessionID: id, start: t0.addingTimeInterval(600), end: t0.addingTimeInterval(4200), now: now)
        let detail = try #require(try fresh().detail(id: id))
        #expect(detail.startedAt == t0.addingTimeInterval(600))
        #expect(detail.endedAt == t0.addingTimeInterval(4200))

        #expect(throws: RepositoryError.invalidTimes) {
            try sessions.setTimes(sessionID: id, start: t0, end: t0.addingTimeInterval(-1), now: now)
        }
        #expect(throws: RepositoryError.invalidTimes) {
            try sessions.logPastSession(start: t0, end: now.addingTimeInterval(3600), now: now)
        }
    }

    @Test func deletingFinishedSessionRemovesEverything() throws {
        // FR-WL-9
        let id = try sessions.logPastSession(start: t0, end: t0.addingTimeInterval(3600), now: later)
        let entryID = try sessions.addEntry(sessionID: id, exerciseID: bench.id)
        try sessions.addSet(entryID: entryID, reps: 5, weightKg: 100)
        try sessions.deleteSession(id: id)
        #expect(try fresh().detail(id: id) == nil)
        #expect(try context.fetchCount(FetchDescriptor<WorkoutSet>()) == 0)
    }

    @Test func lastSessionValuesAreTheHints() throws {
        // NFR-5: the latest earlier session that logged sets for this exercise.
        let older = try sessions.logPastSession(start: t0, end: t0.addingTimeInterval(3600), now: later)
        try sessions.addSet(entryID: try sessions.addEntry(sessionID: older, exerciseID: bench.id), reps: 5, weightKg: 50)
        let newer = try sessions.logPastSession(start: t0.addingTimeInterval(86_400), end: t0.addingTimeInterval(90_000), now: later)
        let newerEntry = try sessions.addEntry(sessionID: newer, exerciseID: bench.id)
        try sessions.addSet(entryID: newerEntry, reps: 8, weightKg: 60)
        try sessions.addSet(entryID: newerEntry, reps: 6, weightKg: 70)
        // A later session with the exercise but no sets yet is skipped.
        let empty = try sessions.logPastSession(start: t0.addingTimeInterval(2 * 86_400), end: t0.addingTimeInterval(2 * 86_400 + 60), now: later)
        try sessions.addEntry(sessionID: empty, exerciseID: bench.id)

        let today = t0.addingTimeInterval(3 * 86_400)
        #expect(try sessions.lastSessionSets(exerciseID: bench.id, before: today)
                == [SetValues(reps: 8, weightKg: 60), SetValues(reps: 6, weightKg: 70)])
        #expect(try sessions.lastSessionSets(exerciseID: bench.id, before: t0.addingTimeInterval(86_400))
                == [SetValues(reps: 5, weightKg: 50)])
        #expect(try sessions.lastSessionSets(exerciseID: pullUp.id, before: today).isEmpty)
    }

    @Test func prRecordsFollowSessionAndEntryOrder() throws {
        // FR-WL-8: records from storage feed the Domain PR check.
        let id = try sessions.logPastSession(start: t0, end: t0.addingTimeInterval(3600), now: later)
        let entryID = try sessions.addEntry(sessionID: id, exerciseID: bench.id)
        let first = try sessions.addSet(entryID: entryID, reps: 5, weightKg: 80)
        _ = try sessions.addSet(entryID: entryID, reps: 5, weightKg: 80)
        let third = try sessions.addSet(entryID: entryID, reps: 3, weightKg: 85)

        let prs = PersonalRecord.newPRSetIDs(try sessions.setRecords(exerciseID: bench.id),
                                            exerciseType: .freeWeight, bodyWeights: [])
        #expect(prs == [first, third])
    }

    @Test func startingFromRoutineCopiesItsExercises() throws {
        // FR-WL-1, FR-RT-3
        let routines = SwiftDataRoutineRepository(context: context)
        let routineID = try routines.create(name: "Pull day", items: [
            (exerciseID: pullUp.id, plannedSetCount: 3), (exerciseID: run.id, plannedSetCount: nil),
        ])
        #expect(try routines.summaries() == [RoutineSummary(id: routineID, name: "Pull day", itemCount: 2)])

        let id = try sessions.startSession(fromRoutine: routineID, at: t0)
        #expect(try fresh().detail(id: id)?.entries.map(\.exerciseName) == ["Pull-up", "Running"])
        #expect(throws: RepositoryError.invalidRoutineName) { try routines.create(name: "  ", items: []) }
    }

    @Test func bodyWeightPromptSavesMeasurement() throws {
        // FR-WL-7: the typed weight becomes a measurement the effective load can use.
        let measurements = SwiftDataMeasurementRepository(context: context)
        #expect(try measurements.bodyWeightSamples().isEmpty)
        try measurements.recordBodyWeight(kg: 75, at: t0)
        #expect(try measurements.bodyWeightSamples() == [BodyWeightSample(takenAt: t0, weightKg: 75)])
        #expect(EffectiveLoad.bodyWeight(at: t0, from: try measurements.bodyWeightSamples()) == 75)
        #expect(throws: RepositoryError.invalidBodyWeight) { try measurements.recordBodyWeight(kg: 0, at: t0) }
    }
}
