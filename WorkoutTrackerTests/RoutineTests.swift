import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// Routines (FR-RT-1 to FR-RT-3) and "Save as routine" on Finish (FR-WL-1),
/// against an in-memory database.
@MainActor
struct RoutineTests {
    let container: ModelContainer
    let context: ModelContext
    let routines: SwiftDataRoutineRepository
    let sessions: SwiftDataSessionRepository
    let exercises: SwiftDataExerciseRepository
    let bench: Exercise
    let pullUp: Exercise
    let run: Exercise

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        container = try ModelContainerFactory.make(inMemory: true)
        context = ModelContext(container)
        routines = SwiftDataRoutineRepository(context: context)
        sessions = SwiftDataSessionRepository(context: context)
        exercises = SwiftDataExerciseRepository(context: context)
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
    private func fresh() -> SwiftDataRoutineRepository {
        SwiftDataRoutineRepository(context: ModelContext(container))
    }

    private func makeRoutine(_ name: String, _ items: [(Exercise, Int?)]) throws -> UUID {
        try routines.create(name: name, items: items.map { (exerciseID: $0.0.id, plannedSetCount: $0.1) })
    }

    // MARK: FR-RT-1

    @Test func createAndRenameTrimNamesAndRejectBlankOnes() throws {
        let id = try routines.create(name: "  Push day ", items: [])
        #expect(try fresh().detail(id: id)?.name == "Push day")

        try routines.rename(id: id, to: " Chest day")
        #expect(try fresh().detail(id: id)?.name == "Chest day")

        #expect(throws: RepositoryError.invalidRoutineName) { try routines.create(name: " \n ", items: []) }
        #expect(throws: RepositoryError.invalidRoutineName) { try routines.rename(id: id, to: "   ") }
        #expect(try fresh().detail(id: id)?.name == "Chest day")
    }

    @Test func newRoutinesGoLastAndReorderIsSaved() throws {
        let a = try makeRoutine("A", [])
        let b = try makeRoutine("B", [])
        let c = try makeRoutine("C", [])
        #expect(try fresh().summaries().map(\.id) == [a, b, c])

        try routines.move(to: [c, a, b])
        #expect(try fresh().summaries().map(\.id) == [c, a, b])

        // Only a reordering of the same routines is accepted.
        #expect(throws: RepositoryError.notFound) { try routines.move(to: [a, b]) }
    }

    @Test func duplicateCopiesItemsAndPlansAndStaysIndependent() throws {
        let original = try makeRoutine("Pull day", [(pullUp, 4), (run, nil)])
        let copy = try routines.duplicate(id: original, name: "Pull day copy")

        let copied = try #require(try fresh().detail(id: copy))
        #expect(copied.name == "Pull day copy")
        #expect(copied.items.map(\.exerciseName) == ["Pull-up", "Running"])
        #expect(copied.items.map(\.plannedSetCount) == [4, nil])
        #expect(try fresh().summaries().map(\.id) == [original, copy])

        // Editing the copy leaves the original alone.
        try routines.setPlannedSetCount(itemID: copied.items[0].id, 2)
        try routines.deleteItem(id: copied.items[1].id)
        let originalDetail = try #require(try fresh().detail(id: original))
        #expect(originalDetail.items.map(\.plannedSetCount) == [4, nil])
    }

    @Test func deletingRoutineDeletesItemsButKeepsExercises() throws {
        let id = try makeRoutine("Push day", [(bench, 3)])
        try routines.delete(id: id)

        let check = ModelContext(container)
        #expect(try check.fetch(FetchDescriptor<Routine>()).isEmpty)
        #expect(try check.fetch(FetchDescriptor<RoutineItem>()).isEmpty)
        #expect(try check.fetchCount(FetchDescriptor<Exercise>()) == 3)
    }

    // MARK: FR-RT-2

    @Test func itemsCanBeAddedPlannedReorderedAndRemoved() throws {
        let id = try makeRoutine("Full body", [])
        let benchItem = try routines.addItem(routineID: id, exerciseID: bench.id, plannedSetCount: 3)
        let pullItem = try routines.addItem(routineID: id, exerciseID: pullUp.id, plannedSetCount: nil)
        let runItem = try routines.addItem(routineID: id, exerciseID: run.id, plannedSetCount: nil)

        try routines.moveItems(routineID: id, to: [runItem, benchItem, pullItem])
        try routines.setPlannedSetCount(itemID: pullItem, 5)
        try routines.setPlannedSetCount(itemID: benchItem, nil)

        var detail = try #require(try fresh().detail(id: id))
        #expect(detail.items.map(\.id) == [runItem, benchItem, pullItem])
        #expect(detail.items.map(\.plannedSetCount) == [nil, nil, 5])

        try routines.deleteItem(id: runItem)
        detail = try #require(try fresh().detail(id: id))
        #expect(detail.items.map(\.exerciseName) == ["Bench Press", "Pull-up"])
        #expect(throws: RepositoryError.notFound) { try routines.moveItems(routineID: id, to: [pullItem]) }
    }

    @Test func plannedSetCountMustBeInRange() throws {
        let id = try makeRoutine("Push day", [])
        #expect(throws: RepositoryError.invalidPlannedSetCount) {
            try routines.addItem(routineID: id, exerciseID: bench.id, plannedSetCount: 0)
        }
        let item = try routines.addItem(routineID: id, exerciseID: bench.id, plannedSetCount: 20)
        #expect(throws: RepositoryError.invalidPlannedSetCount) { try routines.setPlannedSetCount(itemID: item, 21) }
        #expect(try fresh().detail(id: id)?.items.map(\.plannedSetCount) == [20])
    }

    @Test func routineHoldsAtMostOneSessionOfExercises() throws {
        let id = try makeRoutine("Long one", [])
        for _ in 0..<RoutineRules.maxItems {
            try routines.addItem(routineID: id, exerciseID: bench.id, plannedSetCount: nil)
        }
        #expect(throws: RepositoryError.tooManyRoutineItems) {
            try routines.addItem(routineID: id, exerciseID: bench.id, plannedSetCount: nil)
        }
        // Saving a list stops at the limit instead of failing.
        let saved = try routines.create(name: "Saved", items: Array(repeating: (exerciseID: bench.id, plannedSetCount: 30), count: 60))
        let detail = try #require(try fresh().detail(id: saved))
        #expect(detail.items.count == RoutineRules.maxItems)
        #expect(detail.items.first?.plannedSetCount == RoutineRules.plannedSetRange.upperBound)
    }

    @Test func itemsOfDeletedExercisesAreSkipped() throws {
        let dips = try exercises.create(name: "Dips", type: .bodyweight, equipment: .bodyweight,
                                        cardioActivity: nil, muscles: [])
        let id = try makeRoutine("Push day", [(bench, 3), (dips, 2)])
        // Never logged, so it is really deleted; its item loses its exercise.
        #expect(try exercises.delete(dips))

        #expect(try fresh().summaries().first?.itemCount == 1)
        #expect(try fresh().detail(id: id)?.items.map(\.exerciseName) == ["Bench Press"])
    }

    // MARK: FR-RT-3

    @Test func changingRoutineLaterLeavesStartedSessionAlone() throws {
        let id = try makeRoutine("Pull day", [(pullUp, 3), (run, nil)])
        let sessionID = try sessions.startSession(fromRoutine: id, at: t0)

        let items = try #require(try routines.detail(id: id)).items
        try routines.deleteItem(id: items[0].id)
        try routines.addItem(routineID: id, exerciseID: bench.id, plannedSetCount: 5)
        try routines.rename(id: id, to: "Changed")
        #expect(try sessions.detail(id: sessionID)?.entries.map(\.exerciseName) == ["Pull-up", "Running"])

        try routines.delete(id: id)
        #expect(try sessions.detail(id: sessionID)?.entries.map(\.exerciseName) == ["Pull-up", "Running"])
    }

    // MARK: FR-WL-1

    @Test func routineMatchNeedsSameExercisesInSameOrder() {
        let a = UUID(), b = UUID(), c = UUID()
        let routine = RoutineDetail(id: UUID(), name: "Push", items: [a, b].map {
            RoutineItemDetail(id: UUID(), exerciseID: $0, exerciseName: "", exerciseType: .freeWeight, plannedSetCount: 3)
        })
        #expect(RoutineMatch.matching(exerciseIDs: [a, b], in: [routine])?.name == "Push")
        #expect(RoutineMatch.matching(exerciseIDs: [b, a], in: [routine]) == nil)
        #expect(RoutineMatch.matching(exerciseIDs: [a, b, c], in: [routine]) == nil)
        #expect(RoutineMatch.matching(exerciseIDs: [a], in: [routine]) == nil)
        #expect(RoutineMatch.matching(exerciseIDs: [], in: [RoutineDetail(id: UUID(), name: "Empty", items: [])]) == nil)
    }

    private func editor(for sessionID: UUID) -> SessionEditor {
        SessionEditor(
            sessionID: sessionID,
            sessions: sessions,
            measurements: SwiftDataMeasurementRepository(context: context),
            routines: routines,
            didChange: {}
        )
    }

    @Test func finishCanSaveFreeWorkoutAsRoutineWithPlannedSets() throws {
        let sessionID = try sessions.startSession(at: t0)
        let benchEntry = try sessions.addEntry(sessionID: sessionID, exerciseID: bench.id)
        try sessions.addSet(entryID: benchEntry, reps: 5, weightKg: 80)
        try sessions.addSet(entryID: benchEntry, reps: 5, weightKg: 80)
        try sessions.addEntry(sessionID: sessionID, exerciseID: run.id)

        let editor = editor(for: sessionID)
        #expect(editor.savedRoutineName == nil)
        #expect(editor.finish(at: t0.addingTimeInterval(3600), saveAsRoutineNamed: " Bench and run "))

        let saved = try #require(try fresh().details().first)
        #expect(saved.name == "Bench and run")
        #expect(saved.items.map(\.exerciseName) == ["Bench Press", "Running"])
        #expect(saved.items.map(\.plannedSetCount) == [2, nil])
    }

    @Test func workoutAlreadySavedAsRoutineIsNotSavedAgain() throws {
        let routineID = try makeRoutine("Pull day", [(pullUp, 3), (run, nil)])
        let sessionID = try sessions.startSession(fromRoutine: routineID, at: t0)
        let editor = editor(for: sessionID)
        #expect(editor.savedRoutineName == "Pull day")

        #expect(editor.finish(at: t0.addingTimeInterval(3600), saveAsRoutineNamed: "Pull day again"))
        #expect(try fresh().summaries().map(\.name) == ["Pull day"])
        #expect(try sessions.detail(id: sessionID)?.isRunning == false)
    }

    @Test func changedRoutineWorkoutCanBeSavedAsNewRoutine() throws {
        let routineID = try makeRoutine("Pull day", [(pullUp, 3)])
        let sessionID = try sessions.startSession(fromRoutine: routineID, at: t0)
        let editor = editor(for: sessionID)
        editor.addEntry(exerciseID: bench.id)
        #expect(editor.savedRoutineName == nil)

        #expect(editor.finish(at: t0.addingTimeInterval(3600), saveAsRoutineNamed: "Pull and push"))
        #expect(try fresh().summaries().map(\.name) == ["Pull day", "Pull and push"])
    }
}
