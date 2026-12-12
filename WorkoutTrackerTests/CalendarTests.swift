import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// FR-CL-1 to FR-CL-3: the Monday-first month grid, day markers, and the
/// sessions the calendar reads.
struct CalendarGridTests {
    let calendar = CalendarMonth.mondayFirst(timeZone: TimeZone(identifier: "Europe/Istanbul")!)

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// 1 December 2026 is a Tuesday: one blank (Monday) before it.
    @Test func weeksStartOnMonday() {
        let grid = CalendarMonth.grid(containing: date(2026, 12, 12), calendar: calendar)
        #expect(grid.prefix(1).allSatisfy { $0 == nil })
        #expect(grid[1] == calendar.startOfDay(for: date(2026, 12, 1)))
        #expect(grid.compactMap { $0 }.count == 31)
    }

    /// 1 June 2026 is a Monday: no blanks. 1 March 2026 is a Sunday: six.
    @Test func blanksDependOnTheFirstWeekday() {
        #expect(CalendarMonth.grid(containing: date(2026, 6, 15), calendar: calendar).first! != nil)
        let march = CalendarMonth.grid(containing: date(2026, 3, 15), calendar: calendar)
        #expect(march.prefix(6).allSatisfy { $0 == nil } && march[6] != nil)
        #expect(CalendarMonth.grid(containing: date(2028, 2, 10), calendar: calendar).compactMap { $0 }.count == 29)
    }

    @Test func weekdayNamesStartOnMonday() {
        let symbols = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        #expect(CalendarMonth.orderedWeekdaySymbols(symbols, firstWeekday: 2)
                == ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
    }

    @Test func monthsMoveAcrossTheYearEnd() {
        let next = CalendarMonth.month(byAdding: 1, to: date(2026, 12, 31), calendar: calendar)
        #expect(next == calendar.startOfDay(for: date(2027, 1, 1)))
    }

    /// FR-CL-2: one marker per kind; a session with both kinds gives both.
    @Test func markersPerDay() {
        func item(_ start: Date, weight: Bool, cardio: Bool) -> CalendarSessionItem {
            CalendarSessionItem(id: UUID(), startedAt: start, endedAt: start.addingTimeInterval(3_600),
                                hasWeight: weight, hasCardio: cardio, entryCount: 1)
        }
        let markers = CalendarMarkers.markers(
            sessions: [
                item(date(2026, 12, 1), weight: true, cardio: false),
                item(date(2026, 12, 2), weight: false, cardio: true),
                item(date(2026, 12, 3), weight: true, cardio: true),
                item(date(2026, 12, 5), weight: false, cardio: false),
            ],
            measurementDates: [date(2026, 12, 3, hour: 7), date(2026, 12, 4, hour: 23)],
            calendar: calendar
        )
        let day = { calendar.startOfDay(for: date(2026, 12, $0)) }
        #expect(markers[day(1)] == DayMarkers(weight: true))
        #expect(markers[day(2)] == DayMarkers(cardio: true))
        #expect(markers[day(3)] == DayMarkers(weight: true, cardio: true, measurement: true))
        #expect(markers[day(4)] == DayMarkers(measurement: true))
        #expect(markers[day(5)] == nil) // no entries yet: listed, but no marker
    }
}

@MainActor
struct CalendarStorageTests {
    let context: ModelContext

    init() throws {
        context = ModelContext(try ModelContainerFactory.make(inMemory: true))
    }

    @Test func calendarItemsFlagWeightAndCardioAndSkipRunningSessions() throws {
        let exercises = SwiftDataExerciseRepository(context: context)
        let bench = try exercises.create(name: "Bench Press", type: .freeWeight, equipment: .barbell,
                                         cardioActivity: nil, muscles: [])
        let run = try exercises.create(name: "Running", type: .cardio, equipment: .other,
                                       cardioActivity: .running, muscles: [])
        let sessions = SwiftDataSessionRepository(context: context)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        let both = try sessions.create(startedAt: t0, endedAt: t0.addingTimeInterval(3_600))
        try sessions.addEntry(to: both, exercise: bench)
        try sessions.addEntry(to: both, exercise: run)
        let cardio = try sessions.create(startedAt: t0.addingTimeInterval(7_200), endedAt: t0.addingTimeInterval(9_000))
        try sessions.addEntry(to: cardio, exercise: run)
        let running = try sessions.create(startedAt: t0.addingTimeInterval(10_000), endedAt: nil)
        try sessions.addEntry(to: running, exercise: bench)

        let items = try sessions.calendarItems(in: DateInterval(start: t0, duration: 86_400))
        #expect(items.map(\.id) == [both.id, cardio.id])
        #expect(items[0].hasWeight && items[0].hasCardio && items[0].entryCount == 2)
        #expect(!items[1].hasWeight && items[1].hasCardio)
    }
}
