import Foundation
import Observation

/// The calendar's state: the month shown, its finished sessions and
/// measurements, the day markers, and the selected day (FR-CL-1 to FR-CL-3).
/// It only reads: nothing is planned or created here (FR-CL-4).
@Observable
final class CalendarStore {
    /// Monday-first Gregorian calendar in the device's time zone (FR-CL-1, A-5).
    let calendar: Calendar
    /// The first moment of the month shown.
    private(set) var month: Date
    private(set) var sessions: [CalendarSessionItem] = []
    private(set) var measurements: [MeasurementValues] = []
    /// Markers keyed by the start of each day (FR-CL-2).
    private(set) var markers: [Date: DayMarkers] = [:]
    /// The start of the day whose sessions and measurements are listed.
    var selectedDay: Date?

    @ObservationIgnored private let sessionRepository: any SessionRepository
    @ObservationIgnored private let measurementRepository: any MeasurementRepository

    init(
        sessions: any SessionRepository,
        measurements: any MeasurementRepository,
        calendar: Calendar = CalendarMonth.mondayFirst(),
        now: Date = .now
    ) {
        self.sessionRepository = sessions
        self.measurementRepository = measurements
        self.calendar = calendar
        self.month = CalendarMonth.interval(containing: now, calendar: calendar).start
        self.selectedDay = calendar.startOfDay(for: now)
        reload()
    }

    /// The month's cells, Monday first: nil for blanks, else the day's start.
    var grid: [Date?] { CalendarMonth.grid(containing: month, calendar: calendar) }

    func reload() {
        let interval = CalendarMonth.interval(containing: month, calendar: calendar)
        do {
            sessions = try sessionRepository.calendarItems(in: interval)
            measurements = try measurementRepository.values(in: interval)
            markers = CalendarMarkers.markers(
                sessions: sessions,
                measurementDates: measurements.map(\.takenAt),
                calendar: calendar
            )
        } catch {
            assertionFailure("Loading the calendar failed: \(error)")
        }
    }

    func showMonth(byAdding months: Int) {
        month = CalendarMonth.month(byAdding: months, to: month, calendar: calendar)
        selectedDay = nil
        reload()
    }

    func showToday(now: Date = .now) {
        month = CalendarMonth.interval(containing: now, calendar: calendar).start
        selectedDay = calendar.startOfDay(for: now)
        reload()
    }

    func sessions(on day: Date) -> [CalendarSessionItem] {
        sessions.filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
    }

    func measurements(on day: Date) -> [MeasurementValues] {
        measurements.filter { calendar.isDate($0.takenAt, inSameDayAs: day) }
    }
}

extension CalendarStore {
    /// A store over in-memory sample data, for previews.
    static var preview: CalendarStore {
        CalendarStore(sessions: PreviewData.sessionRepository, measurements: PreviewData.measurementRepository)
    }
}
