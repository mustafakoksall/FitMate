import Foundation
import Testing
@testable import WorkoutTracker

// Tests for the section 6 calculations of docs/requirements.md.
// Expected body-fat values were computed independently from the spec formulas.

private func isClose(_ a: Double?, _ b: Double, tolerance: Double = 1e-9) -> Bool {
    guard let a else { return false }
    return abs(a - b) <= tolerance
}

private let day: TimeInterval = 86_400
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

// MARK: - 6.1 Effective load

struct EffectiveLoadTests {
    @Test func freeWeightUsesLoggedWeight() {
        #expect(EffectiveLoad.load(exerciseType: .freeWeight, loggedWeightKg: 80, bodyWeightKg: 75) == 80)
        #expect(EffectiveLoad.load(exerciseType: .freeWeight, loggedWeightKg: 80, bodyWeightKg: nil) == 80)
    }

    @Test func bodyweightAddsBodyWeightToAddedWeight() {
        #expect(EffectiveLoad.load(exerciseType: .bodyweight, loggedWeightKg: 10, bodyWeightKg: 75) == 85)
        // "BW" with nothing added is just the body weight.
        #expect(EffectiveLoad.load(exerciseType: .bodyweight, loggedWeightKg: 0, bodyWeightKg: 75) == 75)
    }

    @Test func bodyweightWithoutBodyWeightHasNoLoad() {
        // FR-WL-7: the app has to ask for the weight instead.
        #expect(EffectiveLoad.load(exerciseType: .bodyweight, loggedWeightKg: 10, bodyWeightKg: nil) == nil)
    }

    @Test func cardioHasNoLoad() {
        #expect(EffectiveLoad.load(exerciseType: .cardio, loggedWeightKg: 0, bodyWeightKg: 75) == nil)
    }

    @Test func bodyWeightIsLatestOnOrBeforeSessionStart() {
        let samples = [
            BodyWeightSample(takenAt: t0, weightKg: 80),
            BodyWeightSample(takenAt: t0.addingTimeInterval(10 * day), weightKg: 78),
            BodyWeightSample(takenAt: t0.addingTimeInterval(20 * day), weightKg: 76),
        ]
        // Unsorted input must not matter.
        let shuffled = [samples[2], samples[0], samples[1]]

        #expect(EffectiveLoad.bodyWeight(at: t0.addingTimeInterval(15 * day), from: shuffled) == 78)
        // A measurement at exactly the session start counts ("on or before").
        #expect(EffectiveLoad.bodyWeight(at: t0.addingTimeInterval(10 * day), from: shuffled) == 78)
        // Later measurements never rewrite an old session.
        #expect(EffectiveLoad.bodyWeight(at: t0.addingTimeInterval(5 * day), from: shuffled) == 80)
        #expect(EffectiveLoad.bodyWeight(at: t0.addingTimeInterval(-1), from: shuffled) == nil)
        #expect(EffectiveLoad.bodyWeight(at: t0, from: []) == nil)
    }
}

// MARK: - 6.2 Max weight PR

struct PersonalRecordTests {
    private func set(_ load: Double, reps: Int = 5, dayOffset: Double, position: Int = 0) -> LoggedSet {
        LoggedSet(id: UUID(), sessionStart: t0.addingTimeInterval(dayOffset * day), position: position, reps: reps, loadKg: load)
    }

    @Test func noSetsNoPR() {
        #expect(PersonalRecord.maxWeight(in: []) == nil)
    }

    @Test func highestLoadWinsAndRepsDoNotMatter() {
        let heavySingle = set(100, reps: 1, dayOffset: 1)
        let sets = [set(90, reps: 10, dayOffset: 0), heavySingle, set(95, reps: 8, dayOffset: 2)]
        #expect(PersonalRecord.maxWeight(in: sets) == heavySingle)
    }

    @Test func tieKeepsEarliestSession() {
        let first = set(100, dayOffset: 1)
        let later = set(100, dayOffset: 5)
        #expect(PersonalRecord.maxWeight(in: [later, first]) == first)
    }

    @Test func tieInSameSessionKeepsEarlierPosition() {
        let earlier = set(100, dayOffset: 1, position: 2)
        let laterInSession = set(100, dayOffset: 1, position: 7)
        #expect(PersonalRecord.maxWeight(in: [laterInSession, earlier]) == earlier)
    }

    @Test func newPROnlyWhenStrictlyHigher() {
        let history = [set(100, dayOffset: 0), set(90, dayOffset: 1)]
        #expect(PersonalRecord.isNewPR(loadKg: 100.5, previous: history))
        // A tie does not beat the PR: the earlier set keeps it.
        #expect(!PersonalRecord.isNewPR(loadKg: 100, previous: history))
        #expect(!PersonalRecord.isNewPR(loadKg: 95, previous: history))
    }

    @Test func firstEverSetIsNewPR() {
        #expect(PersonalRecord.isNewPR(loadKg: 20, previous: []))
    }
}

// MARK: - 6.3 Epley e1RM

struct OneRepMaxTests {
    private func set(_ load: Double, reps: Int, position: Int = 0) -> LoggedSet {
        LoggedSet(id: UUID(), sessionStart: t0, position: position, reps: reps, loadKg: load)
    }

    @Test func epleyFormula() {
        #expect(isClose(OneRepMax.epley(loadKg: 100, reps: 5)?.valueKg, 100 * (1 + 5.0 / 30)))
        #expect(isClose(OneRepMax.epley(loadKg: 60, reps: 10)?.valueKg, 80))
        #expect(isClose(OneRepMax.epley(loadKg: 100, reps: 6)?.valueKg, 120))
    }

    @Test func oneRepIsTheLoadItself() {
        // Epley gives L × (1 + 1/30) at r = 1; the spec says one rep gives L.
        #expect(OneRepMax.epley(loadKg: 140, reps: 1) == E1RMEstimate(valueKg: 140, reliability: .normal))
    }

    // CALC-1: 1 to 12 reps normal, 13 to 20 rough estimate, 21+ no value.

    @Test func upToTwelveRepsIsNormal() {
        let estimate = OneRepMax.epley(loadKg: 80, reps: 12)
        #expect(isClose(estimate?.valueKg, 112))
        #expect(estimate?.reliability == .normal)
    }

    @Test func thirteenToTwentyRepsIsRoughEstimate() {
        let thirteen = OneRepMax.epley(loadKg: 80, reps: 13)
        #expect(isClose(thirteen?.valueKg, 80 * (1 + 13.0 / 30)))
        #expect(thirteen?.reliability == .roughEstimate)

        let twenty = OneRepMax.epley(loadKg: 30, reps: 20)
        #expect(isClose(twenty?.valueKg, 50))
        #expect(twenty?.reliability == .roughEstimate)
    }

    @Test func moreThanTwentyRepsGivesNoValue() {
        #expect(OneRepMax.epley(loadKg: 30, reps: 21) == nil)
        #expect(OneRepMax.epley(loadKg: 30, reps: 50) == nil)
    }

    @Test func invalidRepsOrLoadGiveNoValue() {
        #expect(OneRepMax.epley(loadKg: 80, reps: 0) == nil)
        #expect(OneRepMax.epley(loadKg: 80, reps: -3) == nil)
        #expect(OneRepMax.epley(loadKg: -5, reps: 5) == nil)
    }

    @Test func bestOfSessionSkipsSetsAboveTwentyReps() {
        let sets = [
            set(100, reps: 25, position: 0), // left out
            set(100, reps: 5, position: 1),  // 116.67, normal
            set(115, reps: 1, position: 2),  // 115, normal
        ]
        let best = OneRepMax.best(in: sets)
        #expect(isClose(best?.valueKg, 100 * (1 + 5.0 / 30)))
        #expect(best?.reliability == .normal)
        #expect(OneRepMax.best(in: [sets[0]]) == nil)
        #expect(OneRepMax.best(in: []) == nil)
    }

    @Test func bestOfSessionCanBeRoughEstimate() {
        // 80 × 15 = 120 (rough) beats 100 × 5 = 116.67 (normal): highest value wins, marked rough.
        let best = OneRepMax.best(in: [set(100, reps: 5), set(80, reps: 15, position: 1)])
        #expect(isClose(best?.valueKg, 120))
        #expect(best?.reliability == .roughEstimate)
    }

    @Test func bestOfSessionTiePrefersNormal() {
        // 120 × 1 = 120 (normal) and 80 × 15 = 120 (rough): show the reliable one.
        let best = OneRepMax.best(in: [set(80, reps: 15), set(120, reps: 1, position: 1)])
        #expect(best == E1RMEstimate(valueKg: 120, reliability: .normal))
    }
}

// MARK: - 6.4 Body fat (US Navy)

struct BodyFatTests {
    @Test func maleFormulaRoundedToTenth() {
        let inputs = BodyFatInputs(heightCm: 180, neckCm: 38, waistCm: 85, hipsCm: nil)
        #expect(BodyFat.navy(sex: .male, inputs: inputs) == .percent(16.1)) // 16.1066…
        let second = BodyFatInputs(heightCm: 175, neckCm: 40, waistCm: 100, hipsCm: nil)
        #expect(BodyFat.navy(sex: .male, inputs: second) == .percent(26.0)) // 26.0228…
    }

    @Test func femaleFormulaRoundedToTenth() {
        let inputs = BodyFatInputs(heightCm: 165, neckCm: 33, waistCm: 75, hipsCm: 100)
        #expect(BodyFat.navy(sex: .female, inputs: inputs) == .percent(29.4)) // 29.4342…
        let second = BodyFatInputs(heightCm: 160, neckCm: 32, waistCm: 80, hipsCm: 105)
        #expect(BodyFat.navy(sex: .female, inputs: second) == .percent(36.2)) // 36.1658…
    }

    @Test func reportsWhichInputsAreMissing() {
        let none = BodyFatInputs(heightCm: nil, neckCm: nil, waistCm: nil, hipsCm: nil)
        #expect(BodyFat.navy(sex: .male, inputs: none) == .missing([.height, .neck, .waist]))
        #expect(BodyFat.navy(sex: .female, inputs: none) == .missing([.height, .neck, .waist, .hips]))

        let noHips = BodyFatInputs(heightCm: 165, neckCm: 33, waistCm: 75, hipsCm: nil)
        #expect(BodyFat.navy(sex: .female, inputs: noHips) == .missing([.hips]))
        // Men do not need hips.
        #expect(BodyFat.navy(sex: .male, inputs: noHips) != .missing([.hips]))
    }

    @Test func impossibleMeasurementsAreInvalid() {
        // log10 of zero or a negative number is undefined.
        let waistEqualsNeck = BodyFatInputs(heightCm: 180, neckCm: 40, waistCm: 40, hipsCm: nil)
        #expect(BodyFat.navy(sex: .male, inputs: waistEqualsNeck) == .invalid)
        let tinyFemale = BodyFatInputs(heightCm: 165, neckCm: 50, waistCm: 20, hipsCm: 20)
        #expect(BodyFat.navy(sex: .female, inputs: tinyFemale) == .invalid)
        let zeroHeight = BodyFatInputs(heightCm: 0, neckCm: 38, waistCm: 85, hipsCm: nil)
        #expect(BodyFat.navy(sex: .male, inputs: zeroHeight) == .invalid)
    }

    @Test func missingInputsComeFromLatestEarlierRecordWithDates() {
        let records = [
            BodyMetricSnapshot(takenAt: t0, heightCm: 180, neckCm: 37, waistCm: 90, hipsCm: nil),
            BodyMetricSnapshot(takenAt: t0.addingTimeInterval(10 * day), heightCm: nil, neckCm: 38, waistCm: nil, hipsCm: nil),
            BodyMetricSnapshot(takenAt: t0.addingTimeInterval(20 * day), heightCm: nil, neckCm: nil, waistCm: 85, hipsCm: nil),
            // After the target date: must be ignored.
            BodyMetricSnapshot(takenAt: t0.addingTimeInterval(30 * day), heightCm: 181, neckCm: 39, waistCm: 80, hipsCm: nil),
        ]
        let target = t0.addingTimeInterval(20 * day)
        let resolved = BodyFat.resolveInputs(at: target, from: records.reversed())

        #expect(resolved.inputs == BodyFatInputs(heightCm: 180, neckCm: 38, waistCm: 85, hipsCm: nil))
        #expect(resolved.dates[.height] == t0)
        #expect(resolved.dates[.neck] == t0.addingTimeInterval(10 * day))
        #expect(resolved.dates[.waist] == target)
        #expect(resolved.dates[.hips] == nil)
        #expect(BodyFat.navy(sex: .male, inputs: resolved.inputs) == .percent(16.1))
    }
}

// MARK: - 6.5 Units

struct UnitConversionTests {
    @Test func exactFactors() {
        #expect(UnitConversion.lbToKg(1) == 0.45359237)
        #expect(UnitConversion.milesToKm(1) == 1.609344)
        #expect(UnitConversion.inchesToCm(1) == 2.54)
        #expect(UnitConversion.feetToMetres(1) == 0.3048)
    }

    @Test func knownValues() {
        #expect(isClose(UnitConversion.kgToLb(100), 220.462_262_184_877_6))
        #expect(isClose(UnitConversion.kmToMiles(10), 6.213_711_922_373_339))
        #expect(isClose(UnitConversion.cmToInches(100), 39.370_078_740_157_48))
        #expect(isClose(UnitConversion.metresToFeet(100), 328.083_989_501_312_3))
    }

    @Test func roundTripsDoNotDrift() {
        for value in [0.0, 0.1, 2.5, 72.35, 100, 187.3, 1234.567] {
            #expect(isClose(UnitConversion.lbToKg(UnitConversion.kgToLb(value)), value, tolerance: 1e-12 * max(1, value)))
            #expect(isClose(UnitConversion.milesToKm(UnitConversion.kmToMiles(value)), value, tolerance: 1e-12 * max(1, value)))
            #expect(isClose(UnitConversion.inchesToCm(UnitConversion.cmToInches(value)), value, tolerance: 1e-12 * max(1, value)))
            #expect(isClose(UnitConversion.feetToMetres(UnitConversion.metresToFeet(value)), value, tolerance: 1e-12 * max(1, value)))
        }
    }

    @Test func paceConversions() {
        // 5:00 min/km is 8:02.7 min/mi.
        #expect(isClose(UnitConversion.secondsPerKmToSecondsPerMile(300), 482.8032))
        #expect(isClose(UnitConversion.secondsPerMileToSecondsPerKm(482.8032), 300))
        // Swimming: 2:00 per 100 m is 1200 s per km (FR-CA-4).
        #expect(UnitConversion.secondsPerKmToSecondsPer100m(1200) == 120)
        #expect(UnitConversion.secondsPer100mToSecondsPerKm(120) == 1200)
        // Cycling: 120 s/km is 30 km/h.
        #expect(UnitConversion.secondsPerKmToKmPerHour(120) == 30)
        #expect(UnitConversion.kmPerHourToSecondsPerKm(30) == 120)
        #expect(UnitConversion.secondsPerKmToKmPerHour(0) == nil)
        #expect(UnitConversion.kmPerHourToSecondsPerKm(0) == nil)
    }

    @Test func roundingToTenthForDisplay() {
        #expect(UnitConversion.roundedToTenth(16.106_606) == 16.1)
        #expect(UnitConversion.roundedToTenth(36.165_818) == 36.2)
        #expect(UnitConversion.roundedToTenth(-0.04) == 0)
    }
}
