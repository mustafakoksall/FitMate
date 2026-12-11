import Foundation
import Testing
@testable import WorkoutTracker

// Tests for the workout-logging rules in Domain/Workout (FR-WL-*, FR-CA-*, NFR-5).

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let hour: TimeInterval = 3600

struct SessionClockTests {
    @Test func elapsedComesFromStartTimestamp() {
        // FR-WL-2: 1 h 2 min 3 s after the stored start, whatever happened in between.
        let elapsed = SessionClock.elapsed(since: t0, now: t0.addingTimeInterval(3723))
        #expect(elapsed == 3723)
        #expect(DurationParts(totalSeconds: elapsed).clockText == "1:02:03")
    }

    @Test func elapsedNeverNegative() {
        #expect(SessionClock.elapsed(since: t0, now: t0.addingTimeInterval(-10)) == 0)
    }

    @Test func stopwatchStopsAt24Hours() {
        // FR-WL-11
        let late = t0.addingTimeInterval(30 * hour)
        #expect(SessionClock.elapsed(since: t0, now: late) == 24 * hour)
        #expect(DurationParts(totalSeconds: SessionClock.elapsed(since: t0, now: late)).clockText == "24:00:00")
        #expect(SessionClock.hasReachedLimit(start: t0, now: late))
        #expect(!SessionClock.hasReachedLimit(start: t0, now: t0.addingTimeInterval(23 * hour)))
        #expect(SessionClock.limitDate(forStart: t0) == t0.addingTimeInterval(24 * hour))
    }

    @Test func cardioStopwatchAddsRunningTimeToStoredTime() {
        // FR-CA-2: 10 min already stored, running for 5 more.
        let elapsed = SessionClock.cardioElapsed(stored: 600, runningSince: t0, now: t0.addingTimeInterval(300))
        #expect(elapsed == 900)
        #expect(SessionClock.cardioElapsed(stored: nil, runningSince: nil, now: t0) == 0)
        #expect(SessionClock.cardioLimitDate(stored: 600, runningSince: t0) == t0.addingTimeInterval(24 * hour - 600))
        #expect(SessionClock.cardioLimitDate(stored: 600, runningSince: nil) == nil)
        #expect(SessionClock.cardioElapsed(stored: 23 * hour, runningSince: t0, now: t0.addingTimeInterval(2 * hour)) == 24 * hour)
    }

    @Test func durationParts() {
        let parts = DurationParts(totalSeconds: 346.9)
        #expect(parts == DurationParts(hours: 0, minutes: 5, seconds: 46))
        #expect(parts.minutesSecondsText == "5:46")
        #expect(DurationParts(hours: 1, minutes: 5, seconds: 0).minutesSecondsText == "65:00")
        #expect(!DurationParts(hours: 0, minutes: 60, seconds: 0).isValid)
        #expect(!DurationParts(hours: 0, minutes: 1, seconds: -1).isValid)
        #expect(DurationParts(hours: 2, minutes: 0, seconds: 1).totalSeconds == 7201)
    }
}

struct SessionTimesTests {
    @Test func endMustBeAfterStart() {
        // FR-WL-3
        let now = t0.addingTimeInterval(10 * hour)
        #expect(SessionTimes.problem(start: t0, end: t0.addingTimeInterval(hour), now: now) == nil)
        #expect(SessionTimes.problem(start: t0, end: t0, now: now) == .endNotAfterStart)
        #expect(SessionTimes.problem(start: t0, end: t0.addingTimeInterval(-1), now: now) == .endNotAfterStart)
    }

    @Test func endMayNotBeInTheFuture() {
        #expect(SessionTimes.problem(start: t0, end: t0.addingTimeInterval(2 * hour), now: t0.addingTimeInterval(hour)) == .inFuture)
        // A date picker's "now" a few seconds ahead is fine.
        #expect(SessionTimes.problem(start: t0, end: t0.addingTimeInterval(hour + 30), now: t0.addingTimeInterval(hour)) == nil)
    }
}

struct SetInputTests {
    private func parse(_ reps: String, _ weight: String, hint: SetValues? = nil, bodyweight: Bool = false) -> Result<SetInput.Parsed, SetInput.Problem> {
        SetInput.parse(repsText: reps, weightText: weight, hint: hint, isBodyweight: bodyweight)
    }

    @Test func acceptsWholeRepsAndWeightZeroOrMore() {
        // FR-WL-5
        #expect(parse("8", "60") == .success(.init(reps: 8, weight: 60)))
        #expect(parse("1", "0") == .success(.init(reps: 1, weight: 0)))
        #expect(parse(" 12 ", "62.5") == .success(.init(reps: 12, weight: 62.5)))
    }

    @Test func acceptsDecimalComma() {
        // NFR-6: Turkish uses a comma for decimals.
        #expect(parse("5", "62,5") == .success(.init(reps: 5, weight: 62.5)))
    }

    @Test func rejectsBadReps() {
        #expect(parse("0", "60") == .failure(.repsBelowOne))
        #expect(parse("-3", "60") == .failure(.repsBelowOne))
        #expect(parse("7.5", "60") == .failure(.repsNotWholeNumber))
        #expect(parse("abc", "60") == .failure(.repsNotWholeNumber))
        #expect(parse("", "60") == .failure(.repsMissing))
    }

    @Test func rejectsBadWeight() {
        #expect(parse("5", "-1") == .failure(.weightNegative))
        #expect(parse("5", "x") == .failure(.weightNotNumber))
        #expect(parse("5", "") == .failure(.weightMissing))
    }

    @Test func emptyFieldsTakeTheHint() {
        // NFR-5: last session's values are logged again with one tap.
        let hint = SetValues(reps: 8, weightKg: 60)
        #expect(parse("", "", hint: hint) == .success(.init(reps: 8, weight: 60)))
        #expect(parse("10", "", hint: hint) == .success(.init(reps: 10, weight: 60)))
        #expect(parse("", "65", hint: hint) == .success(.init(reps: 8, weight: 65)))
    }

    @Test func bodyweightWithNothingAddedIsZero() {
        // FR-WL-6: "BW" with no added weight.
        #expect(parse("10", "", bodyweight: true) == .success(.init(reps: 10, weight: 0)))
    }

    @Test func storageRule() {
        #expect(SetInput.isValid(reps: 1, weightKg: 0))
        #expect(!SetInput.isValid(reps: 0, weightKg: 10))
        #expect(!SetInput.isValid(reps: 5, weightKg: -0.5))
        #expect(!SetInput.isValid(reps: 5, weightKg: .infinity))
    }
}

struct SetHintsTests {
    private let last = [SetValues(reps: 8, weightKg: 60), SetValues(reps: 6, weightKg: 70)]

    @Test func sameSetNumberFromLastSession() {
        #expect(SetHints.hint(forSetAt: 0, lastSession: last, thisSession: []) == last[0])
        #expect(SetHints.hint(forSetAt: 1, lastSession: last, thisSession: [SetValues(reps: 9, weightKg: 62.5)]) == last[1])
    }

    @Test func beyondLastSessionRepeatsTheLatestSet() {
        let today = [SetValues(reps: 8, weightKg: 60), SetValues(reps: 6, weightKg: 72.5)]
        #expect(SetHints.hint(forSetAt: 2, lastSession: last, thisSession: today) == today[1])
        #expect(SetHints.hint(forSetAt: 0, lastSession: [], thisSession: []) == nil)
        #expect(SetHints.hint(forSetAt: 1, lastSession: [], thisSession: [today[0]]) == today[0])
    }
}

struct CardioValuesTests {
    @Test func distanceRequiredOthersOptional() {
        // FR-CA-3
        let missing = EntryDetail(
            id: UUID(), exerciseID: UUID(), exerciseName: "Running", exerciseType: .cardio,
            cardioActivity: .running, sets: [], cardio: CardioValues(durationSeconds: 1800), cardioStartedAt: nil
        )
        #expect(missing.isMissingDistance)
        var filled = missing
        filled.cardio.distanceKm = 5
        #expect(!filled.isMissingDistance)
        #expect(filled.cardio.problems.isEmpty)
    }

    @Test func rejectsOutOfRangeValues() {
        #expect(CardioValues(distanceKm: 0).problems == [.distanceNotPositive])
        #expect(CardioValues(paceSecondsPerKm: -1).problems == [.paceNotPositive])
        #expect(CardioValues(elevationGainM: -5).problems == [.elevationNegative])
        #expect(CardioValues(durationSeconds: 25 * hour).problems == [.durationTooLong])
        #expect(CardioValues(distanceKm: 5, elevationGainM: 0).problems.isEmpty)
    }
}

struct DisplayUnitsTests {
    @Test func paceStylePerActivity() {
        // FR-CA-4
        #expect(DisplayUnits.paceStyle(.running, .metric) == .perKilometre)
        #expect(DisplayUnits.paceStyle(.walking, .metric) == .perKilometre)
        #expect(DisplayUnits.paceStyle(.swimming, .metric) == .per100Metres)
        #expect(DisplayUnits.paceStyle(.cycling, .metric) == .kilometresPerHour)
        #expect(DisplayUnits.paceStyle(.running, .imperial) == .perMile)
        #expect(DisplayUnits.paceStyle(.swimming, .imperial) == .per100Metres)
    }

    @Test func swimmingDistanceInMetres() {
        // D-4
        #expect(DisplayUnits.distanceUnit(.swimming, .metric) == .metres)
        #expect(DisplayUnits.distanceUnit(.swimming, .imperial) == .metres)
        #expect(DisplayUnits.distanceUnit(.running, .metric) == .kilometres)
        #expect(DisplayUnits.displayDistance(km: 1.5, .metres) == 1500)
        #expect(DisplayUnits.kilometres(fromDisplay: 750, .metres) == 0.75)
    }

    @Test func paceRoundTripsThroughStoredSecondsPerKm() {
        // Swimming: 1:45 per 100 m is 1050 s per km.
        #expect(DisplayUnits.secondsPerKm(fromDisplay: 105, .per100Metres) == 1050)
        #expect(DisplayUnits.displayPace(secondsPerKm: 1050, .per100Metres) == 105)
        // Cycling: 30 km/h is 120 s per km.
        #expect(DisplayUnits.secondsPerKm(fromDisplay: 30, .kilometresPerHour) == 120)
        #expect(DisplayUnits.displayPace(secondsPerKm: 120, .kilometresPerHour) == 30)
        #expect(DisplayUnits.secondsPerKm(fromDisplay: 0, .kilometresPerHour) == nil)
        // Running: min/km is stored as is.
        #expect(DisplayUnits.secondsPerKm(fromDisplay: 346, .perKilometre) == 346)
    }

    @Test func weightIsMetricUntilSettingsExists() {
        #expect(DisplayUnits.weightUnit(.metric) == .kilograms)
        #expect(DisplayUnits.displayWeight(kg: 60, .metric) == 60)
        #expect(abs(DisplayUnits.kilograms(fromDisplay: DisplayUnits.displayWeight(kg: 60, .imperial), .imperial) - 60) < 1e-9)
    }
}

struct SetLoadTests {
    @Test func bodyweightShowsAddedAndEffectiveLoad() {
        // FR-WL-6: "BW + 10 kg (= 85 kg)"
        #expect(SetLoad.describe(exerciseType: .bodyweight, loggedWeightKg: 10, bodyWeightKg: 75)
                == .bodyweight(addedKg: 10, effectiveKg: 85))
        #expect(SetLoad.describe(exerciseType: .bodyweight, loggedWeightKg: 0, bodyWeightKg: 75)
                == .bodyweight(addedKg: 0, effectiveKg: 75))
        // FR-WL-7: no body weight yet.
        #expect(SetLoad.describe(exerciseType: .bodyweight, loggedWeightKg: 10, bodyWeightKg: nil)
                == .bodyweight(addedKg: 10, effectiveKg: nil))
        #expect(SetLoad.describe(exerciseType: .freeWeight, loggedWeightKg: 60, bodyWeightKg: 75) == .weight(kg: 60))
    }
}

struct NewPRTests {
    private func record(_ day: Double, _ position: Int, _ kg: Double, id: UUID = UUID()) -> SetRecord {
        SetRecord(id: id, sessionStart: t0.addingTimeInterval(day * 86_400), position: position, reps: 5, weightKg: kg)
    }

    @Test func marksSetsThatBeatEveryEarlierSet() {
        // FR-WL-8, section 6.2
        let a = record(0, 0, 60), b = record(0, 1, 70), c = record(1, 0, 70), d = record(2, 0, 72.5), e = record(2, 1, 65)
        let prs = PersonalRecord.newPRSetIDs([e, c, a, d, b], exerciseType: .freeWeight, bodyWeights: [])
        // c ties b, and on a tie the earlier set keeps the PR.
        #expect(prs == [a.id, b.id, d.id])
    }

    @Test func bodyweightUsesBodyWeightOnTheSessionDate() {
        // A pull-up with +0 kg at 80 kg body weight beats +5 kg at 70 kg body weight.
        let first = record(0, 0, 5), second = record(10, 0, 0)
        let weights = [BodyWeightSample(takenAt: t0, weightKg: 70),
                       BodyWeightSample(takenAt: t0.addingTimeInterval(5 * 86_400), weightKg: 80)]
        let prs = PersonalRecord.newPRSetIDs([first, second], exerciseType: .bodyweight, bodyWeights: weights)
        #expect(prs == [first.id, second.id])
        // With no body weight known, no bodyweight set can be ranked.
        #expect(PersonalRecord.newPRSetIDs([first, second], exerciseType: .bodyweight, bodyWeights: []).isEmpty)
    }
}

struct NumberInputTests {
    @Test func parsesDotAndComma() {
        #expect(NumberInput.decimal("2.5") == 2.5)
        #expect(NumberInput.decimal("2,5") == 2.5)
        #expect(NumberInput.decimal("") == nil)
        #expect(NumberInput.decimal("abc") == nil)
        #expect(NumberInput.wholeNumberOrZero("") == 0)
        #expect(NumberInput.wholeNumberOrZero("07") == 7)
        #expect(NumberInput.wholeNumberOrZero("1.5") == nil)
    }
}
