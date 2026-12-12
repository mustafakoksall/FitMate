import SwiftUI

/// The Calendar tab (FR-CL-1 to FR-CL-4): a month with weeks starting on
/// Monday, markers for weight sessions, cardio and measurements, and the
/// selected day's list. Rows open the session or measurement, where it can be
/// edited (A-1). Nothing is planned here.
struct CalendarView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(WorkoutStore.self) private var workouts
    @Environment(BodyStore.self) private var bodyStore
    @Environment(\.locale) private var locale
    @State private var openedSession: SessionRoute?
    @State private var openedMeasurement: MeasurementRoute?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    var body: some View {
        List {
            Section {
                monthHeader
                VStack(spacing: 4) {
                    weekdayHeader
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(Array(store.grid.enumerated()), id: \.offset) { _, day in
                            if let day {
                                DayCell(
                                    day: day,
                                    markers: store.markers[day] ?? DayMarkers(),
                                    isSelected: store.selectedDay == day,
                                    isToday: store.calendar.isDateInToday(day)
                                ) {
                                    store.selectedDay = day
                                }
                            } else {
                                Color.clear.frame(minHeight: 48)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                CalendarLegend()
            }

            if let day = store.selectedDay {
                dayList(day)
            }
        }
        .navigationTitle("Calendar")
        .navigationDestination(item: $openedSession) { route in
            SessionView(sessionID: route.id)
        }
        .navigationDestination(item: $openedMeasurement) { route in
            MeasurementDetailView(measurementID: route.id)
        }
        .onAppear { store.reload() }
        // Edits made from a detail screen, or in other tabs, show at once.
        .onChange(of: workouts.finished) { store.reload() }
        .onChange(of: bodyStore.records) { store.reload() }
    }

    // MARK: Month

    private var monthHeader: some View {
        HStack {
            Button {
                store.showMonth(byAdding: -1)
            } label: {
                Label("Previous month", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
                    .gymTapTarget()
            }
            .buttonStyle(.borderless)
            Spacer()
            Text(store.month, format: .dateTime.month(.wide).year())
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Today") { store.showToday() }
                .buttonStyle(.borderless)
                .gymTapTarget()
            Button {
                store.showMonth(byAdding: 1)
            } label: {
                Label("Next month", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
                    .gymTapTarget()
            }
            .buttonStyle(.borderless)
        }
    }

    private var weekdayHeader: some View {
        var calendar = store.calendar
        calendar.locale = locale
        let symbols = CalendarMonth.orderedWeekdaySymbols(
            calendar.shortStandaloneWeekdaySymbols, firstWeekday: calendar.firstWeekday
        )
        return HStack(spacing: 2) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(verbatim: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondaryText)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Selected day (FR-CL-3)

    @ViewBuilder
    private func dayList(_ day: Date) -> some View {
        let sessions = store.sessions(on: day)
        let measurements = store.measurements(on: day)
        Section {
            if sessions.isEmpty && measurements.isEmpty {
                Text("Nothing logged on this day.")
                    .foregroundStyle(.secondaryText)
            }
            ForEach(sessions) { session in
                Button {
                    openedSession = SessionRoute(id: session.id)
                } label: {
                    CalendarSessionRow(session: session)
                }
                .buttonStyle(.plain)
            }
            ForEach(measurements) { record in
                Button {
                    openedMeasurement = MeasurementRoute(id: record.id)
                } label: {
                    HStack(spacing: 10) {
                        MarkerShape(kind: .measurement)
                        MeasurementRow(record: record, estimate: bodyStore.estimate(for: record))
                    }
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text(day, format: .dateTime.weekday(.wide).day().month(.wide).year())
                .foregroundStyle(.secondaryText)
        }
    }
}

// MARK: - Day cell

private struct DayCell: View {
    var day: Date
    var markers: DayMarkers
    var isSelected: Bool
    var isToday: Bool
    var select: () -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        Button(action: select) {
            VStack(spacing: 3) {
                Text(day, format: .dateTime.day())
                    .font(.body.monospacedDigit().weight(isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.onAccent : (isToday ? Color.accent : Color.primary))
                    .frame(width: 32, height: 32)
                    .background {
                        if isSelected {
                            Circle().fill(Color.accent)
                        } else if isToday {
                            Circle().strokeBorder(Color.accent, lineWidth: 1.5)
                        }
                    }
                HStack(spacing: 3) {
                    if markers.weight { MarkerShape(kind: .weight) }
                    if markers.cardio { MarkerShape(kind: .cardio) }
                    if markers.measurement { MarkerShape(kind: .measurement) }
                }
                .frame(height: 8)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: accessibilityText))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// "Saturday 12 December: weight workout, cardio workout, measurement" (NFR-9).
    private var accessibilityText: String {
        let date = day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
        let kinds = MarkerKind.allCases.filter { markers.has($0) }.map { String(localized: $0.label, in: locale) }
        guard !kinds.isEmpty else { return date }
        return "\(date): \(kinds.formatted(.list(type: .and).locale(locale)))"
    }
}

// MARK: - Markers (FR-CL-2)

/// The three marker kinds. Each has its own colour and its own shape, so the
/// markers can be told apart without seeing colour (NFR-9).
enum MarkerKind: CaseIterable {
    case weight, cardio, measurement

    var label: LocalizedStringResource {
        switch self {
        case .weight: "Weight workout"
        case .cardio: "Cardio workout"
        case .measurement: "Measurement"
        }
    }

    var color: Color {
        switch self {
        case .weight: .markerWeight
        case .cardio: .markerCardio
        case .measurement: .markerMeasurement
        }
    }
}

extension DayMarkers {
    func has(_ kind: MarkerKind) -> Bool {
        switch kind {
        case .weight: weight
        case .cardio: cardio
        case .measurement: measurement
        }
    }
}

/// Weight: a circle. Cardio: a square. Measurement: a diamond.
struct MarkerShape: View {
    var kind: MarkerKind
    var size: CGFloat = 7

    var body: some View {
        Group {
            switch kind {
            case .weight:
                Circle().fill(kind.color)
            case .cardio:
                Rectangle().fill(kind.color)
            case .measurement:
                Rectangle().fill(kind.color)
                    .rotationEffect(.degrees(45))
                    .scaleEffect(0.8)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct CalendarLegend: View {
    var body: some View {
        HStack(spacing: 16) {
            ForEach(MarkerKind.allCases, id: \.self) { kind in
                HStack(spacing: 6) {
                    MarkerShape(kind: kind, size: 9)
                    Text(kind.label)
                        .font(.caption)
                        .foregroundStyle(.secondaryText)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Session row

private struct CalendarSessionRow: View {
    var session: CalendarSessionItem

    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 3) {
                if session.hasWeight { MarkerShape(kind: .weight) }
                if session.hasCardio { MarkerShape(kind: .cardio) }
            }
            .frame(width: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(kindsText).font(.headline)
                Text(verbatim: detailText)
                    .font(.subheadline)
                    .foregroundStyle(.secondaryText)
            }
            Spacer()
            if let end = session.endedAt {
                Text(verbatim: DurationParts(totalSeconds: end.timeIntervalSince(session.startedAt)).clockText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondaryText)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var kindsText: LocalizedStringResource {
        switch (session.hasWeight, session.hasCardio) {
        case (true, true): "Weight and cardio workout"
        case (false, true): "Cardio workout"
        case (true, false): "Weight workout"
        case (false, false): "Workout"
        }
    }

    private var detailText: String {
        let time = session.startedAt.formatted(.dateTime.hour().minute().locale(locale))
        return "\(time) · \(String(localized: "\(session.entryCount) exercises", in: locale))"
    }
}

#Preview {
    NavigationStack { CalendarView() }
        .environment(CalendarStore.preview)
        .environment(WorkoutStore.preview)
        .environment(BodyStore.preview)
        .environment(ExerciseStore.preview)
        .appliesAppSettings()
        .environment(AppSettings.preview)
}
