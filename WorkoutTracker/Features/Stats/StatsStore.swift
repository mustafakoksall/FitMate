import Foundation
import Observation

/// The Stats tab's state: what is chosen, and its points, calculated in
/// Domain/ from the stored sets and measurements each time (FR-ST-1 to FR-ST-5).
@Observable
final class StatsStore {
    enum Topic: CaseIterable, Hashable {
        case strength, cardio, body
    }

    var topic: Topic = .strength { didSet { if topic != oldValue { reload() } } }
    /// The weight exercise shown; nil until one has been logged.
    var exercise: ExerciseSummary? { didSet { if exercise != oldValue { reload() } } }
    var activity: CardioActivity = .running { didSet { if activity != oldValue { reload() } } }
    var metric: BodyMetric = .measured(.weight) { didSet { if metric != oldValue { reload() } } }
    /// FR-ST-5: one filter for every chart.
    var range: StatsRange = .threeMonths

    private(set) var strength = StrengthStats()
    private(set) var cardio = CardioStats()
    private(set) var bodyPoints: [StatsPoint] = []
    /// Today's body-fat estimate, which says what is missing when there is no chart.
    private(set) var bodyFatEstimate: BodyFatEstimate?

    @ObservationIgnored private let sessions: any SessionRepository
    @ObservationIgnored private let measurements: any MeasurementRepository
    @ObservationIgnored private let profiles: any ProfileRepository
    @ObservationIgnored private let calendar = CalendarMonth.mondayFirst()

    /// Nothing is read until the tab opens, so launching the app stays fast.
    init(
        sessions: any SessionRepository,
        measurements: any MeasurementRepository,
        profiles: any ProfileRepository
    ) {
        self.sessions = sessions
        self.measurements = measurements
        self.profiles = profiles
    }

    /// Reads the chosen topic's data and calculates its points.
    func reload(now: Date = .now) {
        do {
            switch topic {
            case .strength:
                guard let exercise else {
                    strength = StrengthStats()
                    return
                }
                strength = StrengthStats(
                    sessions: try sessions.exerciseSessions(exerciseID: exercise.id),
                    exerciseType: exercise.type,
                    bodyWeights: exercise.type == .bodyweight ? try measurements.bodyWeightSamples() : []
                )
            case .cardio:
                cardio = CardioStats(records: try sessions.cardioRecords(activity: activity))
            case .body:
                let records = try measurements.allValues()
                let sex = try profiles.values().sex
                bodyPoints = metric.points(records: records, sex: sex)
                bodyFatEstimate = BodyFat.estimate(at: now, sex: sex, records: records.map(\.bodyMetricSnapshot))
            }
        } catch {
            assertionFailure("Loading the stats failed: \(error)")
        }
    }

    /// When the tab opens: keeps the chosen exercise if it still has logged
    /// sets, else picks the most recently logged weight exercise. Then reads
    /// the data again, since workouts may have changed.
    func appear(logged: ExerciseListContent) {
        let current = logged.all.first { $0.id == exercise?.id }
        let next = current ?? logged.recent.first ?? logged.all.first
        if next != exercise {
            exercise = next // reloads
            if topic == .strength { return }
        }
        reload()
    }

    /// The points inside the chosen range.
    func visible(_ points: [StatsPoint], now: Date = .now) -> [StatsPoint] {
        range.filter(points, now: now, calendar: calendar)
    }

    /// The dates the time axis covers: the whole range up to now, or for all
    /// time from the first point.
    func timeSpan(of points: [StatsPoint], now: Date = .now) -> ClosedRange<Date> {
        let end = max(now, points.last?.date ?? now)
        // At least a day wide, so a first point logged just now still has an axis.
        let start = range.start(now: now, calendar: calendar) ?? points.first?.date ?? end
        return min(start, end.addingTimeInterval(-86_400))...end
    }
}

extension ExerciseStore {
    /// Weight exercises with logged history, the Recent group first. Hidden
    /// ones are included: their history stays (FR-EX-6).
    func loggedWeightExercises(searchText: String = "") -> ExerciseListContent {
        var query = ExerciseQuery()
        query.searchText = searchText
        query.includeHidden = true
        return ExerciseLibrary.content(
            exercises.filter { $0.isUsed && $0.type.isWeight }, query: query, recentIDs: recentIDs
        )
    }
}

extension StatsStore {
    /// A store over in-memory sample data, for previews.
    static var preview: StatsStore {
        StatsStore(
            sessions: PreviewData.sessionRepository,
            measurements: PreviewData.measurementRepository,
            profiles: PreviewData.profileRepository
        )
    }
}
