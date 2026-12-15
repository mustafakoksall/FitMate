import Foundation

/// FR-ST-4: what the body chart can show: any measured value, or body fat %,
/// which is calculated (FR-BM-3).
nonisolated enum BodyMetric: Hashable, CaseIterable, Sendable {
    case measured(MeasurementField)
    case bodyFat

    /// Body weight and body fat first, then the rest in the order of the form.
    static let allCases: [BodyMetric] = [.measured(.weight), .bodyFat]
        + MeasurementField.allCases.filter { $0 != .weight }.map(BodyMetric.measured)

    /// The metric's value in every record that has one, oldest first.
    func points(records: [MeasurementValues], sex: Sex?) -> [StatsPoint] {
        switch self {
        case .measured(let field):
            return records
                .sorted { $0.takenAt < $1.takenAt }
                .compactMap { record in
                    record[field].map { StatsPoint(id: record.id, date: record.takenAt, value: $0) }
                }
        case .bodyFat:
            return Self.bodyFatPoints(records: records, sex: sex)
        }
    }

    /// One point per record that holds a circumference the formula reads, the
    /// same records that show a value in the Body tab (`BodyFat.showsEstimate`).
    private static func bodyFatPoints(records: [MeasurementValues], sex: Sex?) -> [StatsPoint] {
        // Only records the formula can read matter; weight-only ones are skipped for speed.
        let snapshots = records.map(\.bodyMetricSnapshot).filter { snapshot in
            BodyFatInput.allCases.contains { snapshot.value(of: $0) != nil }
        }
        return records
            .filter { BodyFat.showsEstimate(for: $0.bodyMetricSnapshot) }
            .sorted { $0.takenAt < $1.takenAt }
            .compactMap { record in
                let estimate = BodyFat.estimate(at: record.takenAt, sex: sex, records: snapshots)
                guard case .percent(let percent) = estimate.result else { return nil }
                return StatsPoint(id: record.id, date: record.takenAt, value: percent)
            }
    }
}
