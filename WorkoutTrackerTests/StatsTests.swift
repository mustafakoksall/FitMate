import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// The points behind the Stats charts (FR-ST-1 to FR-ST-5), as pure calculations.
struct StatsCalculationTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func day(_ n: Double) -> Date { t0.addingTimeInterval(n * 86_400) }

    private func session(_ n: Double, _ sets: [(reps: Int, kg: Double)]) -> ExerciseSession {
        ExerciseSession(id: UUID(), startedAt: day(n), sets: sets.enumerated().map { index, set in
            SetRecord(id: UUID(), sessionStart: day(n), position: index, reps: set.reps, weightKg: set.kg)
        })
    }

    @Test func bestLoadPerSessionWithThePRHighlighted() {
        // Given out of order, returned oldest first.
        let sessions = [
            session(7, [(5, 80), (3, 90), (8, 70)]),
            session(0, [(5, 60), (5, 65)]),
            session(14, [(1, 90), (5, 85)]),
        ]
        let stats = StrengthStats(sessions: sessions, exerciseType: .freeWeight, bodyWeights: [])
        #expect(stats.bestLoads.map(\.value) == [65, 90, 90])
        #expect(stats.bestLoads.map(\.date) == [day(0), day(7), day(14)])
        // Section 6.2: on a tie the earliest set keeps the PR.
        #expect(stats.record?.id == sessions[0].sets[1].id)
        #expect(stats.recordSessionID == sessions[0].id)
        #expect(!stats.isMissingBodyWeight)
    }

    @Test func bestE1RMMarksRoughEstimatesAndSkipsHighReps() {
        let stats = StrengthStats(sessions: [
            session(0, [(10, 60), (1, 70)]),   // 80 beats 70
            session(1, [(15, 60), (5, 60)]),   // 90 from 15 reps: rough
            session(2, [(25, 40)]),            // above 20 reps: no point (CALC-1)
        ], exerciseType: .freeWeight, bodyWeights: [])
        #expect(stats.bestE1RMs.map(\.value) == [80, 90])
        #expect(stats.bestE1RMs.map(\.isRoughEstimate) == [false, true])
        #expect(stats.bestLoads.count == 3)
    }

    @Test func bodyweightLoadsUseTheWeightAtEachSession() {
        let weights = [
            BodyWeightSample(takenAt: day(20), weightKg: 80),
            BodyWeightSample(takenAt: day(5), weightKg: 75),
        ]
        let stats = StrengthStats(sessions: [
            session(0, [(8, 10)]),   // before any body weight: left out
            session(5, [(8, 10)]),   // on the same moment counts
            session(25, [(8, 0)]),
        ], exerciseType: .bodyweight, bodyWeights: weights)
        #expect(stats.bestLoads.map(\.value) == [85, 80])
        #expect(stats.isMissingBodyWeight)
        #expect(stats.record?.loadKg == 85)
    }

    @Test func noSetsGiveNoPoints() {
        let stats = StrengthStats(sessions: [], exerciseType: .freeWeight, bodyWeights: [])
        #expect(stats == StrengthStats())
    }

    @Test func cardioKeepsTypedPaceAndSkipsMissingValues() {
        func record(_ n: Double, _ position: Int, _ km: Double?, _ pace: Double?) -> CardioRecord {
            CardioRecord(id: UUID(), sessionStart: day(n), position: position, distanceKm: km, paceSecondsPerKm: pace)
        }
        let stats = CardioStats(records: [
            record(3, 1, 4, 310), record(3, 0, 5, nil), record(0, 0, 10, 330), record(1, 0, nil, nil),
        ])
        #expect(stats.distances.map(\.value) == [10, 5, 4])
        #expect(stats.paces.map(\.value) == [330, 310])
    }

    @Test func bodyMetricPointsAndCalculatedBodyFat() {
        func record(_ n: Double, _ change: (inout MeasurementValues) -> Void) -> MeasurementValues {
            var values = MeasurementValues(takenAt: day(n))
            change(&values)
            return values
        }
        let records = [
            record(10) { $0.waistCm = 83 },                      // neck and height from day 0
            record(5) { $0.weightKg = 79 },                      // weight only: no body-fat point
            record(0) { $0.heightCm = 178; $0.neckCm = 38; $0.waistCm = 85; $0.weightKg = 80 },
        ]
        #expect(BodyMetric.measured(.weight).points(records: records, sex: .male).map(\.value) == [80, 79])

        let fat = BodyMetric.bodyFat.points(records: records, sex: .male)
        #expect(fat.map(\.date) == [day(0), day(10)])
        // The same values the Body tab shows for these records.
        let snapshots = records.map(\.bodyMetricSnapshot)
        let expected = [day(0), day(10)].map { BodyFat.estimate(at: $0, sex: .male, records: snapshots).result }
        #expect(fat.map { BodyFatResult.percent($0.value) } == expected)
        // Without a sex there is no formula.
        #expect(BodyMetric.bodyFat.points(records: records, sex: nil).isEmpty)
    }

    @Test func everyMeasurementFieldHasAChart() {
        #expect(Set(BodyMetric.allCases) == Set(MeasurementField.allCases.map(BodyMetric.measured) + [.bodyFat]))
    }

    @Test func rangesKeepTheRightPoints() throws {
        var calendar = CalendarMonth.mondayFirst()
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        func date(_ text: String) throws -> Date { try Date(text + "T12:00:00Z", strategy: .iso8601) }
        let now = try date("2026-03-31")
        let points = try ["2021-01-01", "2025-03-30", "2025-03-31", "2025-12-31", "2026-02-27", "2026-02-28", "2026-03-31"]
            .map { StatsPoint(id: UUID(), date: try date($0), value: 1) }
        func count(_ range: StatsRange) -> Int { range.filter(points, now: now, calendar: calendar).count }
        // One month before 31 March is 28 February, from its first minute.
        #expect(count(.oneMonth) == 2)
        #expect(count(.threeMonths) == 4)
        #expect(count(.oneYear) == 5)
        #expect(count(.allTime) == 7)
    }

    @Test func axesHaveRoomAndRoundPaceMarks() {
        let domain = StatsScale.domain(for: [60, 100])
        #expect(domain.lowerBound < 60 && domain.upperBound > 100)
        // One value, or zeros, still give an axis with some height, never below 0.
        #expect(StatsScale.domain(for: [50]).upperBound > StatsScale.domain(for: [50]).lowerBound)
        #expect(StatsScale.domain(for: [0, 0]).lowerBound == 0)
        #expect(StatsScale.domain(for: [0, 0]).upperBound > 0)
        #expect(StatsScale.paceStep(for: 300...390) == 30)
        #expect(StatsScale.paceStep(for: 600...1_600) == 300)
    }

    @Test func bodyWeightHistoryMatchesASimpleSearch() {
        let samples = [4.0, 1, 9, 6].map { BodyWeightSample(takenAt: day($0), weightKg: 70 + $0) }
        let history = BodyWeightHistory(samples)
        #expect([0.5, 1, 3, 4, 8.9, 9, 30].map { history.weight(at: day($0)) } == [nil, 71, 71, 74, 76, 79, 79])
        #expect(BodyWeightHistory([]).weight(at: t0) == nil)
    }
}

/// The storage queries behind the charts and the faster lists.
@MainActor
struct StatsStorageTests {
    let container: ModelContainer
    let sessions: SwiftDataSessionRepository
    let exercises: SwiftDataExerciseRepository
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        container = try ModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        sessions = SwiftDataSessionRepository(context: context)
        exercises = SwiftDataExerciseRepository(context: context)
    }

    private func log(_ exercise: Exercise, day: Double, sets: [(Int, Double)]) throws -> UUID {
        let session = try sessions.create(
            startedAt: t0.addingTimeInterval(day * 86_400), endedAt: t0.addingTimeInterval(day * 86_400 + 3_600)
        )
        let entry = try sessions.addEntry(to: session, exercise: exercise)
        for (reps, kg) in sets { try sessions.addSet(to: entry, reps: reps, weightKg: kg) }
        return session.id
    }

    @Test func exerciseSessionsGroupSetsOfTheSameSession() throws {
        let bench = try exercises.create(name: "Bench", type: .freeWeight, equipment: .barbell)
        let row = try exercises.create(name: "Row", type: .freeWeight, equipment: .barbell)
        let second = try log(bench, day: 2, sets: [(5, 70)])
        let first = try log(bench, day: 1, sets: [(5, 60), (5, 62.5)])
        _ = try log(row, day: 3, sets: [(5, 50)])
        // The same exercise twice in one session is still one point.
        let twice = try sessions.addEntry(sessionID: second, exerciseID: bench.id)
        try sessions.addSet(entryID: twice, reps: 1, weightKg: 80)
        // An entry without sets adds nothing.
        _ = try log(bench, day: 4, sets: [])

        let result = try sessions.exerciseSessions(exerciseID: bench.id)
        #expect(result.map(\.id) == [first, second])
        #expect(result.map { $0.sets.sorted { $0.position < $1.position }.map(\.weightKg) } == [[60, 62.5], [70, 80]])
        #expect(try sessions.setRecords(exerciseID: bench.id).count == 4)
        #expect(try sessions.finishedSummaries().map(\.setCount) == [0, 1, 2, 2])
        #expect(try sessions.summary(id: second) == sessions.finishedSummaries()[2])
    }

    @Test func lastSessionSetsLooksPastEntriesWithoutSets() throws {
        let bench = try exercises.create(name: "Bench", type: .freeWeight, equipment: .barbell)
        _ = try log(bench, day: 0, sets: [(8, 55)])
        for day in 1...7 { _ = try log(bench, day: Double(day), sets: []) }
        let before = t0.addingTimeInterval(20 * 86_400)
        #expect(try sessions.lastSessionSets(exerciseID: bench.id, before: before) == [SetValues(reps: 8, weightKg: 55)])
        #expect(try sessions.lastSessionSets(exerciseID: bench.id, before: t0) == [])
    }

    @Test func cardioRecordsIncludeCustomExercisesOfTheActivity() throws {
        let run = try exercises.create(name: "Running", type: .cardio, equipment: .other, cardioActivity: .running)
        let trail = try exercises.create(name: "Trail run", type: .cardio, equipment: .other, cardioActivity: .running)
        let swim = try exercises.create(name: "Swimming", type: .cardio, equipment: .other, cardioActivity: .swimming)
        for (index, exercise) in [run, trail, swim].enumerated() {
            let session = try sessions.create(startedAt: t0.addingTimeInterval(Double(index)), endedAt: t0.addingTimeInterval(60))
            let entry = try sessions.addEntry(to: session, exercise: exercise)
            try sessions.updateCardio(entryID: entry.id, CardioValues(distanceKm: Double(index + 1), paceSecondsPerKm: 300))
        }
        #expect(Set(try sessions.cardioRecords(activity: .running).compactMap(\.distanceKm)) == [1, 2])
        #expect(try sessions.cardioRecords(activity: .swimming).compactMap(\.distanceKm) == [3])
        #expect(try sessions.cardioRecords(activity: .walking).isEmpty)
    }

    @Test func recentExercisesAndUsedFlagWithManyEntriesOfOneExercise() throws {
        let old = try exercises.create(name: "Old", type: .freeWeight, equipment: .barbell)
        let often = try exercises.create(name: "Often", type: .freeWeight, equipment: .barbell)
        let never = try exercises.create(name: "Never", type: .freeWeight, equipment: .barbell)
        _ = try log(old, day: 0, sets: [])
        // More entries than one batch, so the search has to read further back.
        for day in 1...120 { _ = try log(often, day: Double(day), sets: []) }
        #expect(try exercises.recentExerciseIDs(limit: 10) == [often.id, old.id])
        let used = Dictionary(uniqueKeysWithValues: try exercises.summaries(includeHidden: true).map { ($0.id, $0.isUsed) })
        #expect(used == [old.id: true, often.id: true, never.id: false])
    }

    @Test func editingAWorkoutUpdatesItsLineInThePastList() throws {
        let bench = try exercises.create(name: "Bench", type: .freeWeight, equipment: .barbell)
        let first = try log(bench, day: 0, sets: [(5, 60)])
        let second = try log(bench, day: 1, sets: [(5, 60)])
        let context = ModelContext(container)
        let store = WorkoutStore(
            sessions: sessions,
            measurements: SwiftDataMeasurementRepository(context: context),
            routines: SwiftDataRoutineRepository(context: context)
        )
        let editor = store.makeEditor(sessionID: first)
        let entry = try #require(editor.detail?.entries.first)
        editor.addSet(entryID: entry.id, reps: 5, weightKg: 65)
        #expect(store.finished.map(\.setCount) == [1, 2])
        // Moved after the other one: the order follows.
        editor.setTimes(start: t0.addingTimeInterval(3 * 86_400), end: t0.addingTimeInterval(3 * 86_400 + 60))
        if editor.message == nil { #expect(store.finished.map(\.id) == [first, second]) }
        editor.delete()
        #expect(store.finished.map(\.id) == [second])
    }
}
