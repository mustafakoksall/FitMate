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
}
