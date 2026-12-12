import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// FR-BM-1 to FR-BM-4 and section 6.4: measurement rules, form input, body-fat
/// estimates with their input dates, and the repository.
struct MeasurementRuleTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func anySubsetIsValidButAnEmptyRecordIsNot() {
        var values = MeasurementValues(takenAt: now)
        #expect(MeasurementRules.problems(values, now: now) == [.empty])
        values.leftCalfCm = 38
        #expect(MeasurementRules.problems(values, now: now).isEmpty)
    }

    @Test func outOfRangeValuesAndFutureDatesAreRefused() {
        var values = MeasurementValues(takenAt: now.addingTimeInterval(60))
        values.weightKg = 0
        values.heightCm = 300
        values.waistCm = 85
        values.rightArmCm = -1
        #expect(MeasurementRules.problems(values, now: now) == [
            .futureDate, .outOfRange(.weight), .outOfRange(.height), .outOfRange(.rightArm),
        ])
    }

    @Test func leftAndRightAreSeparateFields() {
        var values = MeasurementValues(takenAt: now)
        for limb in MeasurementLimb.allCases {
            values[limb.left] = 30
            values[limb.right] = 31
        }
        #expect(values.leftArmCm == 30 && values.rightArmCm == 31)
        #expect(values.leftForearmCm == 30 && values.rightForearmCm == 31)
        #expect(values.leftThighCm == 30 && values.rightThighCm == 31)
        #expect(values.leftCalfCm == 30 && values.rightCalfCm == 31)
        #expect(values.filledFields.count == 8)
    }

    /// FR-SE-1: typed in the user's units, stored in metric.
    @Test func formTextIsConvertedToMetric() {
        let base = MeasurementValues(takenAt: now)
        let result = MeasurementInput.values(
            base: base, takenAt: now,
            texts: [.weight: "176,4", .waist: "33.5", .neck: ""],
            feet: "5", inches: "10",
            unchanged: [], system: .imperial, now: now
        )
        #expect(result.problems.isEmpty)
        #expect(abs((result.values.weightKg ?? 0) - 176.4 * 0.45359237) < 1e-9)
        #expect(abs((result.values.waistCm ?? 0) - 33.5 * 2.54) < 1e-9)
        #expect(abs((result.values.heightCm ?? 0) - 70 * 2.54) < 1e-9)
        #expect(result.values.neckCm == nil)
        #expect(result.values.id == base.id)
    }

    @Test func formReportsTextThatIsNotANumber() {
        let result = MeasurementInput.values(
            base: MeasurementValues(takenAt: now), takenAt: now,
            texts: [.chest: "abc", .height: "180"],
            feet: "", inches: "", unchanged: [], system: .metric, now: now
        )
        #expect(result.problems == [.notNumber(.chest)])
    }

    /// Section 6.5: an untouched field keeps its unrounded stored value.
    @Test func untouchedFieldsKeepTheirStoredValue() {
        var base = MeasurementValues(takenAt: now)
        base.weightKg = 80.123
        let result = MeasurementInput.values(
            base: base, takenAt: now,
            texts: [.weight: "176.6"], feet: "", inches: "",
            unchanged: [.weight], system: .imperial, now: now
        )
        #expect(result.values.weightKg == 80.123)
    }
}

struct BodyFatEstimateTests {
    let day: TimeInterval = 86_400
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Section 6.4: missing inputs come from the latest earlier record, with its date.
    @Test func estimateShowsWhichDateEachInputCameFrom() {
        let records = [
            BodyMetricSnapshot(takenAt: t0, heightCm: 180, neckCm: nil, waistCm: nil, hipsCm: nil),
            BodyMetricSnapshot(takenAt: t0.addingTimeInterval(day), heightCm: nil, neckCm: 38, waistCm: 90, hipsCm: 99),
            BodyMetricSnapshot(takenAt: t0.addingTimeInterval(2 * day), heightCm: nil, neckCm: nil, waistCm: 85, hipsCm: nil),
        ]
        let estimate = BodyFat.estimate(at: t0.addingTimeInterval(2 * day), sex: .male, records: records)
        #expect(estimate.result == .percent(16.1))
        // Hips aren't used by the male formula, so no date is shown for them.
        #expect(estimate.inputDates == [
            .height: t0, .neck: t0.addingTimeInterval(day), .waist: t0.addingTimeInterval(2 * day),
        ])
    }

    @Test func laterRecordsAreNotUsed() {
        let records = [
            BodyMetricSnapshot(takenAt: t0, heightCm: nil, neckCm: 38, waistCm: 85, hipsCm: nil),
            BodyMetricSnapshot(takenAt: t0.addingTimeInterval(day), heightCm: 180, neckCm: nil, waistCm: nil, hipsCm: nil),
        ]
        #expect(BodyFat.estimate(at: t0, sex: .male, records: records).result == .missing([.height]))
    }

    /// FR-BM-3: the app says which input is needed.
    @Test func missingInputsDependOnSex() {
        let records = [BodyMetricSnapshot(takenAt: t0, heightCm: 165, neckCm: 33, waistCm: 75, hipsCm: nil)]
        #expect(BodyFat.estimate(at: t0, sex: .female, records: records).result == .missing([.hips]))
        #expect(BodyFat.estimate(at: t0, sex: nil, records: records).isMissingSex)
        #expect(BodyFat.estimate(at: t0, sex: .male, records: []).result == .missing([.height, .neck, .waist]))
    }

    @Test func onlyRecordsWithABodyFatCircumferenceShowAnEstimate() {
        let weightOnly = BodyMetricSnapshot(takenAt: t0, heightCm: 180, neckCm: nil, waistCm: nil, hipsCm: nil)
        let waist = BodyMetricSnapshot(takenAt: t0, heightCm: nil, neckCm: nil, waistCm: 85, hipsCm: nil)
        #expect(!BodyFat.showsEstimate(for: weightOnly))
        #expect(BodyFat.showsEstimate(for: waist))
    }
}

/// The measurement repository against an in-memory store.
@MainActor
struct MeasurementStorageTests {
    let container: ModelContainer
    let context: ModelContext
    let measurements: SwiftDataMeasurementRepository
    let profiles: SwiftDataProfileRepository
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        container = try ModelContainerFactory.make(inMemory: true)
        context = ModelContext(container)
        measurements = SwiftDataMeasurementRepository(context: context)
        profiles = SwiftDataProfileRepository(context: context)
    }

    @Test func createEditAndDeleteARecord() throws {
        var values = MeasurementValues(takenAt: now.addingTimeInterval(-3_600))
        values.waistCm = 85
        values.leftArmCm = 36
        values.rightArmCm = 36.5
        let id = try measurements.create(values, now: now)

        var stored = try #require(try measurements.values(id: id))
        #expect(stored == values)

        // FR-BM-4: edit the date and values.
        stored.takenAt = now.addingTimeInterval(-7_200)
        stored.waistCm = nil
        stored.neckCm = 38
        try measurements.update(stored, now: now)
        #expect(try measurements.values(id: id) == stored)

        try measurements.delete(id: id)
        #expect(try measurements.values(id: id) == nil)
        #expect(try measurements.allValues().isEmpty)
    }

    @Test func invalidRecordsAreRefused() throws {
        #expect(throws: RepositoryError.invalidMeasurement) {
            try measurements.create(MeasurementValues(takenAt: now), now: now)
        }
        var future = MeasurementValues(takenAt: now.addingTimeInterval(60))
        future.weightKg = 80
        #expect(throws: RepositoryError.invalidMeasurement) { try measurements.create(future, now: now) }
        #expect(try measurements.allValues().isEmpty)
    }

    /// A-2: the newest height on record is also the profile height.
    @Test func newestHeightBecomesTheProfileHeight() throws {
        try profiles.setHeight(cm: 178, at: now.addingTimeInterval(-10 * 86_400))

        var newer = MeasurementValues(takenAt: now.addingTimeInterval(-86_400))
        newer.heightCm = 179
        let newerID = try measurements.create(newer, now: now)
        #expect(try profiles.values().heightCm == 179)

        // A back-dated height leaves the profile alone.
        var older = MeasurementValues(takenAt: now.addingTimeInterval(-20 * 86_400))
        older.heightCm = 175
        try measurements.create(older, now: now)
        #expect(try profiles.values().heightCm == 179)

        // Deleting the newest height falls back to the next newest.
        try measurements.delete(id: newerID)
        #expect(try profiles.values().heightCm == 178)
    }

    @Test func recordsInAnIntervalAreOldestFirst() throws {
        for hours in [5.0, 1.0, 30.0] {
            var values = MeasurementValues(takenAt: now.addingTimeInterval(-hours * 3_600))
            values.weightKg = 80
            try measurements.create(values, now: now)
        }
        let lastDay = DateInterval(start: now.addingTimeInterval(-86_400), end: now)
        let dates = try measurements.values(in: lastDay).map(\.takenAt)
        #expect(dates == [now.addingTimeInterval(-5 * 3_600), now.addingTimeInterval(-3_600)])
    }
}

/// NFR-6: every Body and Calendar label has Turkish text.
struct BodyLocalisationTests {
    @Test func labelsAreTranslated() {
        let turkish = Locale(identifier: "tr")
        let english = Locale(identifier: "en")
        let labels = MeasurementField.allCases.map(\.label)
            + MeasurementLimb.allCases.map(\.label)
            + MarkerKind.allCases.map(\.label)
        for label in labels {
            #expect(String(localized: label, in: turkish) != String(localized: label, in: english), "\(label.key)")
        }
        #expect(UnitText.bodyFat(16.1, locale: english) == "16.1%")
        #expect(UnitText.bodyFat(16.1, locale: turkish) == "%16,1")
    }
}
