import SwiftUI

/// A cardio entry: its own stopwatch or a typed duration (FR-CA-2), and distance,
/// pace and elevation gain typed by hand (FR-CA-3), in the activity's units (FR-CA-4).
/// Fields save when they lose focus or Return is pressed.
struct CardioEntryRows: View {
    var editor: SessionEditor
    var entry: EntryDetail
    /// The stopwatch is offered only while the session runs.
    var isSessionRunning: Bool

    private enum Field: Hashable { case hours, minutes, seconds, distance, paceMinutes, paceSeconds, speed, elevation }

    @Environment(\.unitSystem) private var units
    @Environment(\.locale) private var locale
    @FocusState private var focus: Field?
    @State private var hours = ""
    @State private var minutes = ""
    @State private var seconds = ""
    @State private var distance = ""
    @State private var paceMinutes = ""
    @State private var paceSeconds = ""
    @State private var speed = ""
    @State private var elevation = ""
    @State private var problem: LocalizedStringResource?

    private var activity: CardioActivity { entry.cardioActivity ?? .running }
    private var distanceUnit: DistanceUnit { DisplayUnits.distanceUnit(activity, units) }
    private var paceStyle: PaceStyle { DisplayUnits.paceStyle(activity, units) }
    private var elevationUnit: ElevationUnit { DisplayUnits.elevationUnit(units) }

    var body: some View {
        Group {
            durationRow

            LabeledContent("Distance") {
                HStack {
                    GymNumberField(title: "Distance", text: $distance, keypad: .decimal, width: 96)
                        .focused($focus, equals: .distance)
                    Text(verbatim: UnitText.distanceSymbol(distanceUnit, locale: locale)).foregroundStyle(.secondaryText)
                }
            }
            if entry.isMissingDistance {
                Label("Distance required", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.danger)
            }

            LabeledContent("Pace") {
                HStack(spacing: 4) {
                    if paceStyle.isSpeed {
                        GymNumberField(title: "Speed", text: $speed, keypad: .decimal, width: 84)
                            .focused($focus, equals: .speed)
                    } else {
                        GymNumberField(title: "Minutes", text: $paceMinutes, keypad: .whole, width: 56)
                            .focused($focus, equals: .paceMinutes)
                        Text(verbatim: ":")
                        GymNumberField(title: "Seconds", text: $paceSeconds, keypad: .whole, width: 56)
                            .focused($focus, equals: .paceSeconds)
                    }
                    Text(verbatim: UnitText.paceSymbol(paceStyle, locale: locale)).foregroundStyle(.secondaryText)
                }
            }

            LabeledContent("Elevation gain") {
                HStack {
                    GymNumberField(title: "Elevation gain", text: $elevation, keypad: .decimal, width: 84)
                        .focused($focus, equals: .elevation)
                    Text(verbatim: UnitText.elevationSymbol(elevationUnit, locale: locale)).foregroundStyle(.secondaryText)
                }
            }

            if let problem {
                Text(problem).font(.footnote).foregroundStyle(.danger)
            }
        }
        .onAppear(perform: loadFields)
        .onChange(of: entry) {
            // Show what storage holds (e.g. after the stopwatch stops), but never
            // overwrite a field the user is typing in.
            if focus == nil { loadFields() }
        }
        .onChange(of: focus) { old, _ in
            if old != nil { commit() }
        }
        .onSubmit(commit)
        .onDisappear(perform: commit)
        // FR-WL-11 applies to this stopwatch too: it stops itself at 24 hours.
        .task(id: entry.cardioStartedAt) {
            guard let limit = SessionClock.cardioLimitDate(
                stored: entry.cardio.durationSeconds, runningSince: entry.cardioStartedAt
            ) else { return }
            let wait = limit.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            editor.stopCardioStopwatch(entryID: entry.id, at: limit)
            editor.message = "The stopwatch stopped at 24 hours. Check the duration."
        }
    }

    @ViewBuilder
    private var durationRow: some View {
        if let runningSince = entry.cardioStartedAt {
            HStack {
                Text("Duration")
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(verbatim: DurationParts(totalSeconds: SessionClock.cardioElapsed(
                        stored: entry.cardio.durationSeconds, runningSince: runningSince, now: context.date
                    )).clockText)
                    .font(.title2.monospacedDigit())
                }
                Button {
                    editor.stopCardioStopwatch(entryID: entry.id)
                } label: {
                    Label("Stop stopwatch", systemImage: "stop.circle.fill")
                        .labelStyle(.iconOnly)
                        .font(.title)
                        .foregroundStyle(.danger)
                        .gymTapTarget()
                }
                .buttonStyle(.borderless)
            }
        } else {
            LabeledContent("Duration") {
                HStack(spacing: 4) {
                    GymNumberField(title: "Hours", text: $hours, prompt: "0", keypad: .whole, width: 48)
                        .focused($focus, equals: .hours)
                    Text(verbatim: ":")
                    GymNumberField(title: "Minutes", text: $minutes, prompt: "00", keypad: .whole, width: 52)
                        .focused($focus, equals: .minutes)
                    Text(verbatim: ":")
                    GymNumberField(title: "Seconds", text: $seconds, prompt: "00", keypad: .whole, width: 52)
                        .focused($focus, equals: .seconds)
                    if isSessionRunning {
                        Button {
                            commit()
                            editor.startCardioStopwatch(entryID: entry.id)
                        } label: {
                            Label("Start stopwatch", systemImage: "play.circle.fill")
                                .labelStyle(.iconOnly)
                                .font(.title)
                                .gymTapTarget()
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    // MARK: Fields ↔ stored values

    private func loadFields() {
        let cardio = entry.cardio
        if let duration = cardio.durationSeconds {
            let parts = DurationParts(totalSeconds: duration)
            hours = "\(parts.hours)"
            minutes = String(format: "%02d", parts.minutes)
            seconds = String(format: "%02d", parts.seconds)
        } else {
            hours = ""; minutes = ""; seconds = ""
        }
        distance = cardio.distanceKm.map {
            UnitText.number(DisplayUnits.displayDistance(km: $0, distanceUnit), fractionDigits: UnitText.distanceFractionDigits(distanceUnit), locale: locale)
        } ?? ""
        paceMinutes = ""; paceSeconds = ""; speed = ""
        if let pace = cardio.paceSecondsPerKm, let value = DisplayUnits.displayPace(secondsPerKm: pace, paceStyle) {
            if paceStyle.isSpeed {
                speed = UnitText.number(value, locale: locale)
            } else {
                let parts = DurationParts(totalSeconds: value.rounded())
                paceMinutes = "\(parts.hours * 60 + parts.minutes)"
                paceSeconds = String(format: "%02d", parts.seconds)
            }
        }
        elevation = cardio.elevationGainM.map {
            UnitText.number(DisplayUnits.displayElevation(metres: $0, elevationUnit), fractionDigits: 0, locale: locale)
        } ?? ""
    }

    /// Parses every field. Nothing is saved while any field is invalid.
    private func commit() {
        var values = entry.cardio
        problem = nil

        // A running stopwatch owns the duration.
        if entry.cardioStartedAt == nil {
            if [hours, minutes, seconds].allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                values.durationSeconds = nil
            } else {
                guard let h = NumberInput.wholeNumberOrZero(hours),
                      let m = NumberInput.wholeNumberOrZero(minutes),
                      let s = NumberInput.wholeNumberOrZero(seconds),
                      DurationParts(hours: h, minutes: m, seconds: s).isValid else {
                    problem = "Duration: minutes and seconds must be whole numbers from 0 to 59."
                    return
                }
                values.durationSeconds = DurationParts(hours: h, minutes: m, seconds: s).totalSeconds
            }
        }

        if distance.trimmingCharacters(in: .whitespaces).isEmpty {
            values.distanceKm = nil
        } else {
            guard let typed = NumberInput.decimal(distance), typed > 0 else {
                problem = "Distance must be a number more than 0."
                return
            }
            values.distanceKm = DisplayUnits.kilometres(fromDisplay: typed, distanceUnit)
        }

        if paceStyle.isSpeed {
            if speed.trimmingCharacters(in: .whitespaces).isEmpty {
                values.paceSecondsPerKm = nil
            } else {
                guard let typed = NumberInput.decimal(speed), typed > 0,
                      let pace = DisplayUnits.secondsPerKm(fromDisplay: typed, paceStyle) else {
                    problem = "Speed must be a number more than 0."
                    return
                }
                values.paceSecondsPerKm = pace
            }
        } else if [paceMinutes, paceSeconds].allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            values.paceSecondsPerKm = nil
        } else {
            guard let m = NumberInput.wholeNumberOrZero(paceMinutes),
                  let s = NumberInput.wholeNumberOrZero(paceSeconds),
                  m >= 0, (0..<60).contains(s), m * 60 + s > 0,
                  let pace = DisplayUnits.secondsPerKm(fromDisplay: Double(m * 60 + s), paceStyle) else {
                problem = "Pace must be more than 0, with seconds from 0 to 59."
                return
            }
            values.paceSecondsPerKm = pace
        }

        if elevation.trimmingCharacters(in: .whitespaces).isEmpty {
            values.elevationGainM = nil
        } else {
            guard let typed = NumberInput.decimal(elevation), typed >= 0 else {
                problem = "Elevation gain must be a number, 0 or more."
                return
            }
            values.elevationGainM = DisplayUnits.metres(fromDisplay: typed, elevationUnit)
        }

        // A field shown rounded (e.g. 5.23 km for 5.2345) keeps its stored value
        // unless the user changed it, and nothing is written when nothing changed.
        let merged = Self.keepingUnchanged(values, stored: entry.cardio, distanceUnit: distanceUnit)
        if merged != entry.cardio {
            editor.updateCardio(entryID: entry.id, merged)
        }
    }

    private static func keepingUnchanged(_ typed: CardioValues, stored: CardioValues, distanceUnit: DistanceUnit) -> CardioValues {
        var result = typed
        // Half of the last digit shown, in stored units.
        let distanceTolerance = DisplayUnits.kilometres(
            fromDisplay: distanceUnit == .metres ? 0.5 : 0.005, distanceUnit
        )
        if close(typed.durationSeconds, stored.durationSeconds, tolerance: 0.5) { result.durationSeconds = stored.durationSeconds }
        if close(typed.distanceKm, stored.distanceKm, tolerance: distanceTolerance) { result.distanceKm = stored.distanceKm }
        if close(typed.paceSecondsPerKm, stored.paceSecondsPerKm, tolerance: 0.5) { result.paceSecondsPerKm = stored.paceSecondsPerKm }
        if close(typed.elevationGainM, stored.elevationGainM, tolerance: 0.5) { result.elevationGainM = stored.elevationGainM }
        return result
    }

    private static func close(_ a: Double?, _ b: Double?, tolerance: Double) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (a?, b?): abs(a - b) <= tolerance
        default: false
        }
    }
}
