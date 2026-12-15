import SwiftUI

/// The Stats tab (FR-ST-1 to FR-ST-5): charts for a weight exercise, a cardio
/// activity or a body metric, with one time range for every chart shown.
struct StatsView: View {
    @Environment(StatsStore.self) private var store
    @Environment(ExerciseStore.self) private var exercises
    @Environment(ProfileStore.self) private var profile
    @State private var isPickingExercise = false

    var body: some View {
        @Bindable var store = store

        List {
            Section {
                Picker("Statistics for", selection: $store.topic) {
                    ForEach(StatsStore.Topic.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                switch store.topic {
                case .strength:
                    if let exercise = store.exercise { exerciseButton(exercise) }
                case .cardio:
                    Picker("Activity", selection: $store.activity) {
                        ForEach(CardioActivity.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .frame(minHeight: 44)
                case .body:
                    Picker("Body metric", selection: $store.metric) {
                        ForEach(BodyMetric.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .frame(minHeight: 44)
                }

                Picker("Period", selection: $store.range) {
                    ForEach(StatsRange.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .listRowSeparator(.hidden)

            switch store.topic {
            case .strength: StrengthCharts()
            case .cardio: CardioCharts()
            case .body: BodyMetricChart()
            }
        }
        .navigationTitle("Stats")
        .sheet(isPresented: $isPickingExercise) {
            StatsExercisePicker { store.exercise = $0 }
        }
        .onAppear {
            exercises.reload()
            store.appear(logged: exercises.loggedWeightExercises())
        }
        // On Mac, Settings is its own window, so these can change while this is open.
        .onChange(of: profile.values) { store.reload() }
        .onChange(of: exercises.exercises) { store.appear(logged: exercises.loggedWeightExercises()) }
    }

    private func exerciseButton(_ exercise: ExerciseSummary) -> some View {
        Button {
            isPickingExercise = true
        } label: {
            LabeledContent("Exercise") {
                HStack(spacing: 4) {
                    Text(verbatim: exercise.name)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
                .foregroundStyle(.accent)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A chart with its title above and an optional note below.
private struct ChartSection<Chart: View, Note: View>: View {
    var title: LocalizedStringKey
    @ViewBuilder var chart: Chart
    @ViewBuilder var note: Note

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                chart
                note
                    .font(.footnote)
                    .foregroundStyle(.secondaryText)
            }
            .padding(.vertical, 4)
        } header: {
            SectionHeader(title)
        }
    }
}

/// FR-ST-1 and FR-ST-2: best effective load with the PR, and best e1RM, per session.
private struct StrengthCharts: View {
    @Environment(StatsStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.unitSystem) private var units

    var body: some View {
        let stats = store.strength
        if stats.bestLoads.isEmpty {
            Section {
                if stats.isMissingBodyWeight {
                    Text("Bodyweight exercises need your body weight. Record it in Body, dated on or before the workouts.")
                        .foregroundStyle(.secondaryText)
                } else {
                    Text("Log sets of a weight exercise to see its progress here.")
                        .foregroundStyle(.secondaryText)
                }
            }
        } else {
            if let record = stats.record { recordSection(record) }

            ChartSection(title: "Best effective load per session") {
                let points = store.visible(stats.bestLoads)
                StatsChart(
                    points: points,
                    timeSpan: store.timeSpan(of: stats.bestLoads),
                    style: weightStyle,
                    color: .markerWeight,
                    record: stats.record.map { StatsRecord(pointID: stats.recordSessionID, value: $0.loadKg) }
                )
            } note: {
                if stats.isMissingBodyWeight {
                    Text("Workouts dated before your first recorded body weight are left out.")
                }
            }

            ChartSection(title: "Best estimated 1RM per session") {
                StatsChart(
                    points: store.visible(stats.bestE1RMs),
                    // The same dates as the chart above, so the two line up.
                    timeSpan: store.timeSpan(of: stats.bestLoads),
                    style: weightStyle,
                    color: .markerWeight
                )
            } note: {
                if store.visible(stats.bestE1RMs).contains(where: \.isRoughEstimate) {
                    HStack(spacing: 8) {
                        RoughEstimateMarker(color: .markerWeight)
                        Text("Rough estimate, from a set of 13 to 20 reps")
                    }
                }
            }
        }
    }

    /// The all-time PR in words, whatever period is shown.
    private func recordSection(_ record: LoggedSet) -> some View {
        Section {
            LabeledContent {
                Text(verbatim: UnitText.weight(kg: record.loadKg, units, locale: locale))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("All-time max weight PR")
                    Text("\(Text(record.sessionStart, format: .dateTime.day().month().year())) · \(record.reps) reps")
                        .font(.footnote)
                        .foregroundStyle(.secondaryText)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var weightStyle: StatsValueStyle {
        StatsValueStyle(
            plotted: { DisplayUnits.displayWeight(kg: $0, units) },
            text: { UnitText.weight(kg: $0, units, locale: locale) },
            axisText: { "\(UnitText.tenths($0, locale: locale)) \(UnitText.weightSymbol(units, locale: locale))" }
        )
    }
}

/// FR-ST-3: distance and pace over time.
private struct CardioCharts: View {
    @Environment(StatsStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.unitSystem) private var units

    var body: some View {
        let stats = store.cardio
        if stats.distances.isEmpty && stats.paces.isEmpty {
            Section {
                Text("Log this activity in a workout to see its distance and pace here.")
                    .foregroundStyle(.secondaryText)
            }
        } else {
            // The same dates on both charts, so they line up.
            let timeSpan = store.timeSpan(of: stats.distances.isEmpty ? stats.paces : stats.distances)

            ChartSection(title: "Distance") {
                StatsChart(
                    points: store.visible(stats.distances), timeSpan: timeSpan, style: distanceStyle, color: .markerCardio
                )
            } note: {}

            ChartSection(title: paceStyle.isSpeed ? "Speed" : "Pace") {
                StatsChart(
                    points: store.visible(stats.paces), timeSpan: timeSpan, style: paceValueStyle, color: .markerCardio
                )
            } note: {
                if !paceStyle.isSpeed {
                    // The axis shows only times, so the unit is named here.
                    Text("In \(UnitText.paceSymbol(paceStyle, locale: locale)). Faster is higher.")
                }
            }
        }
    }

    private var paceStyle: PaceStyle { DisplayUnits.paceStyle(store.activity, units) }

    private var distanceStyle: StatsValueStyle {
        let unit = DisplayUnits.distanceUnit(store.activity, units)
        let symbol = UnitText.distanceSymbol(unit, locale: locale)
        let digits = UnitText.distanceFractionDigits(unit)
        return StatsValueStyle(
            plotted: { DisplayUnits.displayDistance(km: $0, unit) },
            text: {
                let value = DisplayUnits.displayDistance(km: $0, unit)
                return "\(UnitText.number(value, fractionDigits: digits, locale: locale)) \(symbol)"
            },
            axisText: { "\(UnitText.number($0, fractionDigits: digits, locale: locale)) \(symbol)" }
        )
    }

    private var paceValueStyle: StatsValueStyle {
        let style = paceStyle
        return StatsValueStyle(
            plotted: { DisplayUnits.displayPace(secondsPerKm: $0, style) },
            text: { UnitText.pace(secondsPerKm: $0, style, locale: locale) ?? "" },
            axisText: { value in
                style.isSpeed
                    ? "\(UnitText.number(value, locale: locale)) \(UnitText.paceSymbol(style, locale: locale))"
                    : DurationParts(totalSeconds: value.rounded()).minutesSecondsText
            },
            isPace: !style.isSpeed
        )
    }
}

/// FR-ST-4: one body metric over time, or calculated body fat %.
private struct BodyMetricChart: View {
    @Environment(StatsStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.unitSystem) private var units

    var body: some View {
        let metric = store.metric
        if store.bodyPoints.isEmpty {
            Section {
                // Body fat can say which input it needs (FR-BM-3).
                if metric == .bodyFat, let estimate = store.bodyFatEstimate {
                    BodyFatRows(estimate: estimate)
                } else {
                    Text("Record this in Body to see it here.")
                        .foregroundStyle(.secondaryText)
                }
            }
        } else {
            ChartSection(title: LocalizedStringKey(String(localized: metric.label, in: locale))) {
                StatsChart(
                    points: store.visible(store.bodyPoints),
                    timeSpan: store.timeSpan(of: store.bodyPoints),
                    style: style(metric),
                    color: .markerMeasurement
                )
            } note: {
                if metric == .bodyFat { Text("Estimate, US Navy method") }
            }
        }
    }

    private func style(_ metric: BodyMetric) -> StatsValueStyle {
        StatsValueStyle(
            plotted: { metric.display($0, units) },
            text: { metric.text($0, units, locale: locale) },
            axisText: { number in
                switch metric {
                case .bodyFat:
                    UnitText.bodyFat(number, locale: locale)
                case .measured(let field):
                    switch field.kind {
                    case .weight:
                        "\(UnitText.tenths(number, locale: locale)) \(UnitText.weightSymbol(units, locale: locale))"
                    case .height, .circumference:
                        "\(UnitText.tenths(number, locale: locale)) \(UnitText.lengthSymbol(DisplayUnits.lengthUnit(units), locale: locale))"
                    }
                }
            }
        )
    }
}

/// Chooses the weight exercise to chart: those with logged sets, recent first.
private struct StatsExercisePicker: View {
    var onPick: (ExerciseSummary) -> Void

    @Environment(ExerciseStore.self) private var exercises
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    var body: some View {
        let content = exercises.loggedWeightExercises(searchText: searchText)
        NavigationStack {
            List {
                if !content.recent.isEmpty {
                    Section(titled: "Recent") { rows(content.recent) }
                }
                Section(titled: "All exercises") { rows(content.all) }
            }
            .overlay {
                if content.all.isEmpty { ContentUnavailableView.search(text: searchText) }
            }
            .searchable(text: $searchText, prompt: Text("Search exercises"))
            .navigationTitle("Choose exercise")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private func rows(_ list: [ExerciseSummary]) -> some View {
        ForEach(list) { exercise in
            Button {
                onPick(exercise)
                dismiss()
            } label: {
                ExerciseRow(exercise: exercise).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
    }
}

#Preview {
    NavigationStack { StatsView() }
        .environment(StatsStore.preview)
        .environment(ExerciseStore.preview)
        .environment(ProfileStore.preview)
        .appliesAppSettings()
        .environment(AppSettings.preview)
}
