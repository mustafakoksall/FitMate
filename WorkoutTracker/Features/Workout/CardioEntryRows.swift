import SwiftUI

/// A cardio entry: its own stopwatch or a typed duration (FR-CA-2), and distance,
/// pace and elevation gain typed by hand (FR-CA-3), in the activity's units (FR-CA-4).
/// Fields save when they lose focus or Return is pressed; `CardioForm` makes sure
/// that only the fields the user edited are written.
struct CardioEntryRows: View {
    var editor: SessionEditor
    var entry: EntryDetail
    /// The stopwatch is offered only while the session runs.
    var isSessionRunning: Bool

    private enum Field: Hashable { case hours, minutes, seconds, distance, paceMinutes, paceSeconds, speed, elevation }

    @Environment(\.unitSystem) private var units
    @Environment(\.locale) private var locale
    @FocusState private var focus: Field?
    @State private var form = CardioForm()
    @State private var problem: LocalizedStringResource?

    /// The entry as stored right now. `entry` can be a step behind when a field saves
    /// just after the stopwatch stopped or the workout finished. Nil once deleted.
    private var storedEntry: EntryDetail? { editor.detail?.entries.first { $0.id == entry.id } }

    var body: some View {
        Group {
            durationRow

            LabeledContent("Distance") {
                HStack {
                    GymNumberField(title: "Distance", text: $form.fields.distance, keypad: .decimal, width: 96)
                        .focused($focus, equals: .distance)
                    Text(verbatim: UnitText.distanceSymbol(form.distanceUnit, locale: locale)).foregroundStyle(.secondaryText)
                }
            }
            if entry.isMissingDistance {
                Label("Distance required", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.danger)
            }

            LabeledContent("Pace") {
                HStack(spacing: 4) {
                    if form.paceStyle.isSpeed {
                        GymNumberField(title: "Speed", text: $form.fields.speed, keypad: .decimal, width: 84)
                            .focused($focus, equals: .speed)
                    } else {
                        GymNumberField(title: "Minutes", text: $form.fields.paceMinutes, keypad: .whole, width: 56)
                            .focused($focus, equals: .paceMinutes)
                        Text(verbatim: ":")
                        GymNumberField(title: "Seconds", text: $form.fields.paceSeconds, keypad: .whole, width: 56)
                            .focused($focus, equals: .paceSeconds)
                    }
                    Text(verbatim: UnitText.paceSymbol(form.paceStyle, locale: locale)).foregroundStyle(.secondaryText)
                }
            }

            LabeledContent("Elevation gain") {
                HStack {
                    GymNumberField(title: "Elevation gain", text: $form.fields.elevation, keypad: .decimal, width: 84)
                        .focused($focus, equals: .elevation)
                    Text(verbatim: UnitText.elevationSymbol(form.elevationUnit, locale: locale)).foregroundStyle(.secondaryText)
                }
            }

            if let problem {
                Text(problem).font(.footnote).foregroundStyle(.danger)
            }
        }
        .onAppear(perform: showStoredValues)
        // Show what storage holds, e.g. after the stopwatch stops.
        .onChange(of: entry, showStoredValues)
        .onChange(of: units, showStoredValues)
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
                    GymNumberField(title: "Hours", text: $form.fields.hours, prompt: "0", keypad: .whole, width: 48)
                        .focused($focus, equals: .hours)
                    Text(verbatim: ":")
                    GymNumberField(title: "Minutes", text: $form.fields.minutes, prompt: "00", keypad: .whole, width: 52)
                        .focused($focus, equals: .minutes)
                    Text(verbatim: ":")
                    GymNumberField(title: "Seconds", text: $form.fields.seconds, prompt: "00", keypad: .whole, width: 52)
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

    /// Brings the fields up to date with storage, without losing what is being typed.
    private func showStoredValues() {
        let activity = entry.cardioActivity ?? .running
        let latest = storedEntry ?? entry
        if form.units != units || form.activity != activity {
            // The text is still in the old units: save any edit in those first,
            // then show every value in the new ones (FR-SE-1).
            commit()
            problem = nil
            // Read again: `commit` may just have stored an edit.
            form.load((storedEntry ?? entry).cardio, activity: activity, units: units, locale: locale)
        } else {
            form.refresh(latest.cardio, isStopwatchRunning: latest.cardioStartedAt != nil, locale: locale)
        }
    }

    /// Saves the fields the user edited. Nothing is saved while one of them is invalid.
    private func commit() {
        guard let stored = storedEntry else { return }
        do {
            let values = try form.values(over: stored.cardio, isStopwatchRunning: stored.cardioStartedAt != nil)
            problem = nil
            if values != stored.cardio {
                guard editor.updateCardio(entryID: stored.id, values) else { return }
            }
            form.markSaved()
        } catch {
            problem = error.message
        }
    }
}
