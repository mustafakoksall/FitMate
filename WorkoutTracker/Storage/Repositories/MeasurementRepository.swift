import Foundation
import SwiftData

/// Reads and writes body-metric records (FR-BM-*).
protocol MeasurementRepository {
    /// All records, newest first.
    func all() throws -> [Measurement]
    /// Records taken inside `interval`, oldest first.
    func measurements(in interval: DateInterval) throws -> [Measurement]
    /// The latest record on or before `date` that has a body weight (section 6.1).
    func latestWithWeight(onOrBefore date: Date) throws -> Measurement?
    @discardableResult
    func create(takenAt: Date) throws -> Measurement
    func save() throws
    func delete(_ measurement: Measurement) throws

    /// Every recorded body weight, as plain values for the calculations (section 6.1).
    func bodyWeightSamples() throws -> [BodyWeightSample]
    /// Saves a record holding only a body weight (FR-WL-7).
    func recordBodyWeight(kg: Double, at date: Date) throws

    // MARK: Value-based API (screens)

    /// All records as plain values, newest first.
    func allValues() throws -> [MeasurementValues]
    func values(id: UUID) throws -> MeasurementValues?
    /// Records taken inside `interval`, oldest first (calendar, FR-CL-3).
    func values(in interval: DateInterval) throws -> [MeasurementValues]
    /// The body-fat fields of every record (section 6.4).
    func snapshots() throws -> [BodyMetricSnapshot]
    /// Saves a new record (FR-BM-1, FR-BM-2). Throws `invalidMeasurement` if
    /// `MeasurementRules` refuses it. A height that is now the newest on record
    /// also becomes the profile height.
    @discardableResult
    func create(_ values: MeasurementValues, now: Date) throws -> UUID
    /// Replaces a record's date and values (FR-BM-4).
    func update(_ values: MeasurementValues, now: Date) throws
    /// Deletes a record (FR-BM-4); the screen asks for confirmation first.
    func delete(id: UUID) throws
}

final class SwiftDataMeasurementRepository: MeasurementRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func all() throws -> [Measurement] {
        try context.fetch(FetchDescriptor<Measurement>(sortBy: [SortDescriptor(\.takenAt, order: .reverse)]))
    }

    func measurements(in interval: DateInterval) throws -> [Measurement] {
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<Measurement>(
            predicate: #Predicate { $0.takenAt >= start && $0.takenAt < end },
            sortBy: [SortDescriptor(\.takenAt)]
        )
        return try context.fetch(descriptor)
    }

    func latestWithWeight(onOrBefore date: Date) throws -> Measurement? {
        var descriptor = FetchDescriptor<Measurement>(
            predicate: #Predicate { $0.takenAt <= date && $0.weightKg != nil },
            sortBy: [SortDescriptor(\.takenAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func create(takenAt: Date) throws -> Measurement {
        let measurement = Measurement(takenAt: takenAt)
        context.insert(measurement)
        try context.save()
        return measurement
    }

    func save() throws {
        try context.save()
    }

    func delete(_ measurement: Measurement) throws {
        context.delete(measurement)
        try context.save()
    }

    func bodyWeightSamples() throws -> [BodyWeightSample] {
        let descriptor = FetchDescriptor<Measurement>(
            predicate: #Predicate { $0.weightKg != nil },
            sortBy: [SortDescriptor(\.takenAt)]
        )
        return try context.fetch(descriptor).compactMap { record in
            record.weightKg.map { BodyWeightSample(takenAt: record.takenAt, weightKg: $0) }
        }
    }

    func recordBodyWeight(kg: Double, at date: Date) throws {
        guard kg > 0, kg.isFinite else { throw RepositoryError.invalidBodyWeight }
        let measurement = Measurement(takenAt: date)
        measurement.weightKg = kg
        context.insert(measurement)
        try context.save()
    }

    // MARK: Value-based API

    func allValues() throws -> [MeasurementValues] {
        try all().map(Self.values(of:))
    }

    func values(id: UUID) throws -> MeasurementValues? {
        try fetch(id: id).map(Self.values(of:))
    }

    func values(in interval: DateInterval) throws -> [MeasurementValues] {
        try measurements(in: interval).map(Self.values(of:))
    }

    func snapshots() throws -> [BodyMetricSnapshot] {
        try context.fetch(FetchDescriptor<Measurement>(sortBy: [SortDescriptor(\.takenAt)]))
            .map { Self.values(of: $0).bodyMetricSnapshot }
    }

    @discardableResult
    func create(_ values: MeasurementValues, now: Date) throws -> UUID {
        guard MeasurementRules.problems(values, now: now).isEmpty else { throw RepositoryError.invalidMeasurement }
        let measurement = Measurement(id: values.id, takenAt: values.takenAt)
        Self.copy(values, into: measurement)
        context.insert(measurement)
        try saveSyncingProfileHeight(heightChanged: values.heightCm != nil, extra: measurement)
        return measurement.id
    }

    func update(_ values: MeasurementValues, now: Date) throws {
        guard MeasurementRules.problems(values, now: now).isEmpty else { throw RepositoryError.invalidMeasurement }
        guard let measurement = try fetch(id: values.id) else { throw RepositoryError.notFound }
        let hadHeight = measurement.heightCm != nil
        measurement.takenAt = values.takenAt
        Self.copy(values, into: measurement)
        try saveSyncingProfileHeight(heightChanged: hadHeight || values.heightCm != nil)
    }

    func delete(id: UUID) throws {
        guard let measurement = try fetch(id: id) else { throw RepositoryError.notFound }
        try saveSyncingProfileHeight(heightChanged: measurement.heightCm != nil, excluding: measurement.id)
    }

    // MARK: Helpers

    private func fetch(id: UUID) throws -> Measurement? {
        var descriptor = FetchDescriptor<Measurement>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Saves pending changes in one save. When a height was added, changed or
    /// removed, the profile height first follows the newest height on record
    /// (A-2), so the two never disagree. With no height left on record the
    /// profile keeps its own. `extra` is a record just inserted; `excluding` one
    /// about to be deleted.
    private func saveSyncingProfileHeight(
        heightChanged: Bool,
        extra: Measurement? = nil,
        excluding excludedID: UUID? = nil
    ) throws {
        do {
            if heightChanged {
                // Compared in memory, so unsaved edits count.
                var records = try context.fetch(FetchDescriptor<Measurement>())
                if let extra, !records.contains(where: { $0.id == extra.id }) { records.append(extra) }
                let newest = records
                    .filter { $0.id != excludedID && $0.heightCm != nil }
                    .max { $0.takenAt < $1.takenAt }
                if let height = newest?.heightCm {
                    var profiles = FetchDescriptor<Profile>()
                    profiles.fetchLimit = 1
                    let profile = try context.fetch(profiles).first ?? {
                        let created = Profile()
                        context.insert(created)
                        return created
                    }()
                    if profile.heightCm != height { profile.heightCm = height }
                }
            }
            if let excludedID, let doomed = try fetch(id: excludedID) {
                context.delete(doomed)
            }
            try context.save()
        } catch {
            // Leave nothing half-written: neither the record nor the profile.
            context.rollback()
            throw error
        }
    }

    static func values(of m: Measurement) -> MeasurementValues {
        var values = MeasurementValues(id: m.id, takenAt: m.takenAt)
        values.weightKg = m.weightKg
        values.heightCm = m.heightCm
        values.neckCm = m.neckCm
        values.shouldersCm = m.shouldersCm
        values.chestCm = m.chestCm
        values.waistCm = m.waistCm
        values.hipsCm = m.hipsCm
        values.leftArmCm = m.leftArmCm
        values.rightArmCm = m.rightArmCm
        values.leftForearmCm = m.leftForearmCm
        values.rightForearmCm = m.rightForearmCm
        values.leftThighCm = m.leftThighCm
        values.rightThighCm = m.rightThighCm
        values.leftCalfCm = m.leftCalfCm
        values.rightCalfCm = m.rightCalfCm
        return values
    }

    private static func copy(_ values: MeasurementValues, into m: Measurement) {
        m.weightKg = values.weightKg
        m.heightCm = values.heightCm
        m.neckCm = values.neckCm
        m.shouldersCm = values.shouldersCm
        m.chestCm = values.chestCm
        m.waistCm = values.waistCm
        m.hipsCm = values.hipsCm
        m.leftArmCm = values.leftArmCm
        m.rightArmCm = values.rightArmCm
        m.leftForearmCm = values.leftForearmCm
        m.rightForearmCm = values.rightForearmCm
        m.leftThighCm = values.leftThighCm
        m.rightThighCm = values.rightThighCm
        m.leftCalfCm = values.leftCalfCm
        m.rightCalfCm = values.rightCalfCm
    }
}
