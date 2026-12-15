import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// The cardio fields: only what the user edited is saved, in the units it was typed in
/// (FR-CA-2, FR-CA-3, FR-SE-1).
@MainActor
struct CardioFormTests {
    private let locale = Locale(identifier: "en")
    private let walk = CardioValues(durationSeconds: 2362, distanceKm: 3.5, paceSecondsPerKm: 637, elevationGainM: 92)

    private func form(
        _ cardio: CardioValues, _ activity: CardioActivity = .walking, _ units: UnitSystem = .metric
    ) -> CardioForm {
        var form = CardioForm()
        form.load(cardio, activity: activity, units: units, locale: locale)
        return form
    }

    // MARK: Units

    @Test(arguments: CardioActivity.allCases, UnitSystem.allCases)
    func untouchedFieldsNeverChangeStoredValues(activity: CardioActivity, units: UnitSystem) throws {
        // Values that cannot be shown exactly, in every activity and unit.
        let stored = CardioValues(durationSeconds: 18.0997, distanceKm: 5.2345, paceSecondsPerKm: 361.3, elevationGainM: 40.4)
        let form = form(stored, activity, units)
        #expect(try form.values(over: stored, isStopwatchRunning: false) == stored)
    }

    @Test func switchingUnitsShowsConvertedValuesAndKeepsStoredOnes() throws {
        var form = form(walk)
        #expect(form.fields.distance == "3.5")
        form.load(walk, activity: .walking, units: .imperial, locale: locale)
        #expect(form.fields.distance == "2.17")
        #expect(form.fields.elevation == "302")
        #expect(try form.values(over: walk, isStopwatchRunning: false) == walk)
    }

    @Test func editsAreReadInTheUnitsTheyWereTypedIn() throws {
        var metric = form(walk)
        metric.fields.distance = "4"
        #expect(try metric.values(over: walk, isStopwatchRunning: false).distanceKm == 4)

        var imperial = form(walk, .walking, .imperial)
        imperial.fields.distance = "4"
        let km = try #require(try imperial.values(over: walk, isStopwatchRunning: false).distanceKm)
        #expect(abs(km - 6.437376) < 0.000001)
    }

    // MARK: Stopwatch

    @Test func stoppedTimeIsShownAndKeptWhileDistanceIsBeingTyped() throws {
        var form = form(CardioValues())
        form.fields.distance = "3,5"
        let stopped = CardioValues(durationSeconds: 18)
        form.refresh(stopped, isStopwatchRunning: false, locale: locale)
        #expect(form.fields.seconds == "18")
        #expect(form.fields.distance == "3,5")
        #expect(try form.values(over: stopped, isStopwatchRunning: false)
            == CardioValues(durationSeconds: 18, distanceKm: 3.5))
    }

    @Test func savingBeforeTheFieldsCatchUpKeepsTheStoppedTime() throws {
        // Finish stops the stopwatch and closes the screen: no refresh comes first.
        var form = form(CardioValues())
        form.fields.distance = "5.6"
        #expect(try form.values(over: CardioValues(durationSeconds: 1200), isStopwatchRunning: false)
            == CardioValues(durationSeconds: 1200, distanceKm: 5.6))
    }

    @Test func runningStopwatchOwnsTheDuration() throws {
        var form = form(CardioValues(durationSeconds: 60))
        form.fields.minutes = "99"
        #expect(try form.values(over: CardioValues(durationSeconds: 60), isStopwatchRunning: true).durationSeconds == 60)
        // Invalid text left behind must not come back when the stopwatch stops.
        form.refresh(CardioValues(durationSeconds: 60), isStopwatchRunning: true, locale: locale)
        form.refresh(CardioValues(durationSeconds: 90), isStopwatchRunning: false, locale: locale)
        #expect([form.fields.minutes, form.fields.seconds] == ["01", "30"])
        #expect(try form.values(over: CardioValues(durationSeconds: 90), isStopwatchRunning: false).durationSeconds == 90)
    }

    // MARK: Editing

    @Test func smallSpeedCorrectionsAreSaved() throws {
        let ride = CardioValues(distanceKm: 20, paceSecondsPerKm: 120)
        var form = form(ride, .cycling)
        #expect(form.fields.speed == "30")
        form.fields.speed = "30.1"
        let pace = try #require(try form.values(over: ride, isStopwatchRunning: false).paceSecondsPerKm)
        #expect(abs(3600 / pace - 30.1) < 0.0001)
    }

    @Test func clearedFieldsAreCleared() throws {
        var form = form(walk)
        form.fields.paceMinutes = ""
        form.fields.paceSeconds = " "
        form.fields.elevation = ""
        #expect(try form.values(over: walk, isStopwatchRunning: false)
            == CardioValues(durationSeconds: 2362, distanceKm: 3.5))
    }

    @Test func invalidEditsAreRefused() {
        let edits: [(inout CardioForm.Fields) -> Void] = [
            { $0.seconds = "60" }, { $0.distance = "0" }, { $0.distance = "abc" },
            { $0.paceSeconds = "75" }, { $0.elevation = "-5" },
        ]
        for edit in edits {
            var form = form(walk)
            edit(&form.fields)
            #expect(throws: CardioForm.Invalid.self) {
                try form.values(over: walk, isStopwatchRunning: false)
            }
        }
    }

    @Test func savedTextIsNoLongerAnEdit() throws {
        var form = form(CardioValues())
        form.fields.distance = "3,50"
        form.markSaved()
        form.refresh(CardioValues(distanceKm: 3.5), isStopwatchRunning: false, locale: locale)
        #expect(form.fields.distance == "3.5")
    }

    // MARK: With storage

    /// The sequences that used to lose the time: a distance is still being typed
    /// when the stopwatch is stopped, or when the workout is finished.
    @Test(arguments: [false, true])
    func stopwatchTimeSurvivesAnUnsavedDistance(finishing: Bool) throws {
        let container = try ModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let sessions = SwiftDataSessionRepository(context: context)
        let exercise = try SwiftDataExerciseRepository(context: context).create(
            name: "Walking", type: .cardio, equipment: .other, cardioActivity: .walking, muscles: []
        )
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let sessionID = try sessions.startSession(at: start)
        let entryID = try sessions.addEntry(sessionID: sessionID, exerciseID: exercise.id)
        try sessions.startCardioStopwatch(entryID: entryID, at: start)

        var form = form(CardioValues())
        form.fields.distance = "3.5"
        let end = start.addingTimeInterval(1800)
        if finishing {
            try sessions.finish(sessionID: sessionID, at: end)
        } else {
            try sessions.stopCardioStopwatch(entryID: entryID, at: end)
        }
        let stored = try #require(try sessions.detail(id: sessionID)?.entries.first)
        try sessions.updateCardio(entryID: entryID, form.values(over: stored.cardio, isStopwatchRunning: false))

        let saved = try #require(try sessions.detail(id: sessionID)?.entries.first)
        #expect(saved.cardio == CardioValues(durationSeconds: 1800, distanceKm: 3.5))
    }
}
