import Foundation
import Observation

/// The Body tab's state: every measurement record as plain values, the profile
/// sex for the body-fat formula, and the estimates calculated from them
/// (FR-BM-1 to FR-BM-4). Body fat is calculated here each time, never stored.
@Observable
final class BodyStore {
    /// All records, newest first.
    private(set) var records: [MeasurementValues] = []
    /// The profile sex, which picks the body-fat formula (section 6.4).
    private(set) var sex: Sex?
    /// A problem to show in an alert.
    var message: LocalizedStringResource?

    @ObservationIgnored private let measurements: any MeasurementRepository
    @ObservationIgnored private let profiles: any ProfileRepository
    /// Called after a change that may have moved the profile height (A-2).
    @ObservationIgnored private let didChangeHeight: () -> Void
    @ObservationIgnored private var snapshots: [BodyMetricSnapshot] = []

    init(
        measurements: any MeasurementRepository,
        profiles: any ProfileRepository,
        didChangeHeight: @escaping () -> Void = {}
    ) {
        self.measurements = measurements
        self.profiles = profiles
        self.didChangeHeight = didChangeHeight
        reload()
    }

    /// Reads everything again: on appear (the sex may have changed in
    /// Settings) and after a backup import.
    func reload() {
        do {
            records = try measurements.allValues()
            snapshots = records.map(\.bodyMetricSnapshot)
            sex = try profiles.values().sex
        } catch {
            assertionFailure("Loading measurements failed: \(error)")
        }
    }

    func record(id: UUID) -> MeasurementValues? {
        records.first { $0.id == id }
    }

    /// The estimate for today, from the latest records (section 6.4).
    func currentEstimate(now: Date = .now) -> BodyFatEstimate {
        BodyFat.estimate(at: now, sex: sex, records: snapshots)
    }

    /// The estimate at one record's time, or nil when the record holds none of
    /// the circumferences the formula reads (see `BodyFat.showsEstimate`).
    func estimate(for record: MeasurementValues) -> BodyFatEstimate? {
        guard BodyFat.showsEstimate(for: record.bodyMetricSnapshot) else { return nil }
        return BodyFat.estimate(at: record.takenAt, sex: sex, records: snapshots)
    }

    /// Saves a new record, or the edited one with the same id (FR-BM-1, FR-BM-4).
    /// Returns false if it was refused.
    @discardableResult
    func save(_ values: MeasurementValues, now: Date = .now) -> Bool {
        let isNew = record(id: values.id) == nil
        let touchesHeight = values.heightCm != nil || record(id: values.id)?.heightCm != nil
        let saved = perform {
            if isNew {
                try measurements.create(values, now: now)
            } else {
                try measurements.update(values, now: now)
            }
        }
        if saved && touchesHeight { didChangeHeight() }
        return saved
    }

    /// FR-BM-4: the screen asks for confirmation first.
    func delete(id: UUID) {
        let hadHeight = record(id: id)?.heightCm != nil
        if perform({ try measurements.delete(id: id) }) && hadHeight { didChangeHeight() }
    }

    @discardableResult
    private func perform(_ action: () throws -> Void) -> Bool {
        defer { reload() }
        do {
            try action()
            return true
        } catch RepositoryError.invalidMeasurement {
            message = "Check the values: each must be in a realistic range, and the date can't be in the future."
            return false
        } catch {
            message = "The change could not be saved."
            return false
        }
    }
}

extension BodyStore {
    /// A store over in-memory sample data, for previews.
    static var preview: BodyStore {
        BodyStore(measurements: PreviewData.measurementRepository, profiles: PreviewData.profileRepository)
    }
}
