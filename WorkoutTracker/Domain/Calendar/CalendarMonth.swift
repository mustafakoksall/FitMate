import Foundation

// Domain layer: pure Swift. The month grid and day markers of the calendar
// (FR-CL-1, FR-CL-2). The calendar only shows what was logged: it never plans (FR-CL-4).

/// A finished session as the calendar needs it.
nonisolated struct CalendarSessionItem: Identifiable, Equatable, Sendable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date?
    /// It holds at least one weight (free weight or bodyweight) entry.
    var hasWeight: Bool
    /// It holds at least one cardio entry.
    var hasCardio: Bool
    var entryCount: Int
}

/// The markers shown under one day (FR-CL-2).
nonisolated struct DayMarkers: Equatable, Sendable {
    var weight = false
    var cardio = false
    var measurement = false

    var isEmpty: Bool { !weight && !cardio && !measurement }
}

nonisolated enum CalendarMonth {
    /// The calendar the app uses: Gregorian, weeks starting on Monday whatever
    /// the language (FR-CL-1, A-5), in the device's time zone.
    static func mondayFirst(timeZone: TimeZone = .current, locale: Locale = Locale(identifier: "en")) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = timeZone
        calendar.locale = locale
        return calendar
    }

    /// The whole month that contains `date`, from its first midnight to the next month's.
    static func interval(containing date: Date, calendar: Calendar) -> DateInterval {
        calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: calendar.startOfDay(for: date), duration: 86_400)
    }

    /// The month's cells, row by row: nil for the blanks before the 1st, then the
    /// start of each day. The first column is the calendar's first weekday.
    static func grid(containing date: Date, calendar: Calendar) -> [Date?] {
        let month = interval(containing: date, calendar: calendar)
        let firstWeekday = calendar.component(.weekday, from: month.start)
        let blanks = (firstWeekday - calendar.firstWeekday + 7) % 7
        let dayCount = calendar.range(of: .day, in: .month, for: month.start)?.count ?? 0
        let days: [Date?] = (0..<dayCount).map { calendar.date(byAdding: .day, value: $0, to: month.start) }
        return Array(repeating: nil, count: blanks) + days
    }

    /// Weekday names (Sunday first, as `Calendar` gives them) reordered so the
    /// calendar's first weekday comes first.
    static func orderedWeekdaySymbols(_ symbols: [String], firstWeekday: Int) -> [String] {
        guard symbols.count == 7 else { return symbols }
        return (0..<7).map { symbols[(firstWeekday - 1 + $0) % 7] }
    }

    /// The first moment of the month before or after the one holding `date`.
    static func month(byAdding months: Int, to date: Date, calendar: Calendar) -> Date {
        let start = interval(containing: date, calendar: calendar).start
        return calendar.date(byAdding: .month, value: months, to: start) ?? start
    }
}

nonisolated enum CalendarMarkers {
    /// The markers of each day, keyed by the day's start (FR-CL-2). A session
    /// with both weight and cardio entries gives both markers. A session with
    /// no entries gives none, though the day still lists it.
    static func markers(
        sessions: [CalendarSessionItem],
        measurementDates: [Date],
        calendar: Calendar
    ) -> [Date: DayMarkers] {
        var result: [Date: DayMarkers] = [:]
        for session in sessions {
            let day = calendar.startOfDay(for: session.startedAt)
            if session.hasWeight { result[day, default: DayMarkers()].weight = true }
            if session.hasCardio { result[day, default: DayMarkers()].cardio = true }
        }
        for date in measurementDates {
            result[calendar.startOfDay(for: date), default: DayMarkers()].measurement = true
        }
        return result
    }
}
