import Foundation

// Domain layer: pure Swift. What the Stats charts draw (FR-ST-1 to FR-ST-5).
// Every point is calculated from logged sets and measurements when a chart
// opens; nothing here is stored. All values are metric.

/// FR-ST-5: the time-range filter every chart has.
nonisolated enum StatsRange: String, CaseIterable, Hashable, Sendable {
    case oneMonth, threeMonths, oneYear, allTime

    /// The first moment shown, at the start of a day. Nil for all time.
    func start(now: Date, calendar: Calendar) -> Date? {
        let date: Date? = switch self {
        case .oneMonth: calendar.date(byAdding: .month, value: -1, to: now)
        case .threeMonths: calendar.date(byAdding: .month, value: -3, to: now)
        case .oneYear: calendar.date(byAdding: .year, value: -1, to: now)
        case .allTime: nil
        }
        return date.map { calendar.startOfDay(for: $0) }
    }

    /// The points inside the range, in the order given.
    func filter(_ points: [StatsPoint], now: Date, calendar: Calendar) -> [StatsPoint] {
        guard let start = start(now: now, calendar: calendar) else { return points }
        return points.filter { $0.date >= start }
    }
}

/// One point of a chart.
nonisolated struct StatsPoint: Identifiable, Equatable, Sendable {
    /// The session, cardio entry or measurement the point comes from.
    var id: UUID
    var date: Date
    /// Metric: kilograms, kilometres, seconds per km, centimetres or percent.
    var value: Double
    /// CALC-1: an e1RM from a set of 13 to 20 reps, drawn with its own marker.
    var isRoughEstimate = false
}

/// The value axis of a chart.
nonisolated enum StatsScale {
    /// The lowest to the highest value with some room around them, so the line
    /// fills the chart and a label fits above its top. Values here are never
    /// negative, so neither is the axis.
    static func domain(for values: [Double]) -> ClosedRange<Double> {
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        // Equal values would give an axis with no height.
        let span = high > low ? high - low : max(high * 0.1, 1)
        return max(0, low - span * 0.1)...(high + span * 0.15)
    }

    /// Seconds between the marks of a pace axis, so labels land on round times
    /// such as 5:30 and there are at most about five of them.
    static func paceStep(for domain: ClosedRange<Double>) -> Double {
        let span = domain.upperBound - domain.lowerBound
        let steps: [Double] = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1_800]
        return steps.first { span / $0 <= 5 } ?? 3_600
    }
}
