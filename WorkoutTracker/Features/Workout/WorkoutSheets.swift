import SwiftUI

/// FR-WL-1: ends the session, with an optional "Save as routine".
/// Cardio entries need a distance first (FR-CA-3).
struct FinishSheet: View {
    var detail: SessionDetail
    var name: (EntryDetail) -> String
    /// The routine that already holds these exercises, if any; then no new one is offered.
    var alreadySavedAs: String?
    /// The routine name, or nil to save no routine. Returns false if it failed.
    var onFinish: (String?) -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var savesRoutine = false
    @State private var routineName = ""

    private var missingDistance: [EntryDetail] { detail.entriesMissingDistance }
    private var savesNewRoutine: Bool { savesRoutine && alreadySavedAs == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Duration") {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(verbatim: DurationParts(totalSeconds: SessionClock.elapsed(since: detail.startedAt, now: context.date)).clockText)
                                .monospacedDigit()
                                .foregroundStyle(.secondaryText)
                        }
                    }
                    LabeledContent("Exercises") { Text(verbatim: "\(detail.entries.count)").foregroundStyle(.secondaryText) }
                    LabeledContent("Sets") { Text(verbatim: "\(detail.setCount)").foregroundStyle(.secondaryText) }
                }

                if !missingDistance.isEmpty {
                    Section {
                        Label {
                            Text("Add the distance for \(missingDistance.map(name).formatted(.list(type: .and).locale(locale))) before finishing.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .foregroundStyle(.danger)
                    }
                }

                if let alreadySavedAs {
                    Section {
                        Label {
                            Text("These exercises are already saved as the routine “\(alreadySavedAs)”.")
                        } icon: {
                            Image(systemName: "checkmark.circle.fill")
                        }
                    }
                } else {
                    Section {
                        Toggle("Save as routine", isOn: $savesRoutine)
                            .frame(minHeight: 44)
                        if savesRoutine {
                            TextField("Routine name", text: $routineName, prompt: Text("Routine name").foregroundStyle(.secondaryText))
                        }
                    } footer: {
                        Text("Optional. The workout is saved either way.")
                            .foregroundStyle(.secondaryText)
                    }
                }
            }
            .navigationTitle("Finish workout?")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finish") {
                        if onFinish(savesNewRoutine ? routineName : nil) { dismiss() }
                    }
                    .disabled(!missingDistance.isEmpty
                              || (savesNewRoutine && RoutineRules.name(routineName) == nil))
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 340)
        #endif
    }
}

/// FR-WL-11: the stopwatch stopped at 24 hours; ask for the real end time.
struct TimeLimitSheet: View {
    var start: Date
    var onFinish: (Date) -> Bool

    @State private var end = Date.now

    private var latest: Date { min(.now, SessionClock.limitDate(forStart: start)) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("The stopwatch stopped after 24 hours. When did this workout really end?")
                    DatePicker("End", selection: $end, in: start.addingTimeInterval(60)...latest)
                }
            }
            .navigationTitle("Workout left open?")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finish") { _ = onFinish(end) }
                }
            }
            .onAppear { end = latest }
        }
        .interactiveDismissDisabled()
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 220)
        #endif
    }
}

/// FR-WL-7: a bodyweight exercise was logged and no body weight is recorded yet.
struct BodyWeightSheet: View {
    /// The weight in kilograms; the caller saves it as a measurement.
    var onSave: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.unitSystem) private var units
    @Environment(\.locale) private var locale
    @State private var weightText = ""
    @State private var showsProblem = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Bodyweight sets count your body weight. Enter your current weight; it is saved as a body measurement.")
                    LabeledContent {
                        HStack {
                            GymNumberField(title: "Body weight", text: $weightText, keypad: .decimal, width: 96)
                            Text(verbatim: UnitText.weightSymbol(units, locale: locale)).foregroundStyle(.secondaryText)
                        }
                    } label: {
                        Text("Body weight")
                    }
                    if showsProblem {
                        Text("Body weight must be more than 0.").foregroundStyle(.danger)
                    }
                }
            }
            .navigationTitle("Your body weight")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 240)
        #endif
    }

    private func save() {
        guard let typed = NumberInput.decimal(weightText), typed > 0 else {
            showsProblem = true
            return
        }
        onSave(DisplayUnits.kilograms(fromDisplay: typed, units))
        dismiss()
    }
}

/// FR-WL-3: a past workout entered by hand, start and end first.
struct PastSessionSheet: View {
    var onCreate: (Date, Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var start = Date.now.addingTimeInterval(-3600)
    @State private var end = Date.now

    private var problem: SessionTimes.Problem? {
        SessionTimes.problem(start: start, end: end, now: .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Start", selection: $start, in: ...Date.now)
                DatePicker("End", selection: $end, in: ...Date.now)
                if problem == .endNotAfterStart {
                    Text("The end time must be after the start time.").foregroundStyle(.danger)
                }
            }
            .navigationTitle("Log past workout")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(start, end)
                        dismiss()
                    }
                    .disabled(problem != nil)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 220)
        #endif
    }
}

/// FR-WL-4: drag entries into a new order. Each move is saved at once (NFR-3).
struct ReorderEntriesSheet: View {
    struct Item: Identifiable {
        var id: UUID
        var name: String
    }

    var onMove: ([UUID]) -> Void
    @State private var items: [Item]
    @Environment(\.dismiss) private var dismiss

    init(entries: [(id: UUID, name: String)], onMove: @escaping ([UUID]) -> Void) {
        self.onMove = onMove
        _items = State(initialValue: entries.map { Item(id: $0.id, name: $0.name) })
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    Text(verbatim: item.name)
                        .frame(minHeight: 44)
                }
                .onMove { source, destination in
                    items.move(fromOffsets: source, toOffset: destination)
                    onMove(items.map(\.id))
                }
            }
            #if os(iOS)
            .environment(\.editMode, .constant(.active))
            #endif
            .navigationTitle("Reorder exercises")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 400)
        #endif
    }
}

/// FR-RT-1: names a routine, for creating, renaming or duplicating one.
struct RoutineNameSheet: View {
    var title: LocalizedStringResource
    var initialName: String
    var actionTitle: LocalizedStringResource
    /// Returns false if saving failed, so the sheet stays open.
    var onSave: (String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField("Routine name", text: $name, prompt: Text("Routine name").foregroundStyle(.secondaryText))
                    .focused($isFocused)
                    .onSubmit(save)
            }
            .navigationTitle(Text(title))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) { Text(actionTitle) }
                        .disabled(RoutineRules.name(name) == nil)
                }
            }
            .onAppear {
                name = initialName
                isFocused = true
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 160)
        #endif
    }

    private func save() {
        guard RoutineRules.name(name) != nil else { return }
        if onSave(name) { dismiss() }
    }
}
