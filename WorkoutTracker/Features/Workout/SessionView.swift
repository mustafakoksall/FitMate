import SwiftUI
#if os(iOS)
import UIKit
#endif

/// One session's screen, for a running session and for editing a finished one
/// (FR-WL-2 to FR-WL-11, FR-CA-2 to FR-CA-4).
struct SessionView: View {
    var sessionID: UUID

    @Environment(WorkoutStore.self) private var store
    @State private var editor: SessionEditor?

    var body: some View {
        Group {
            if let editor, let detail = editor.detail {
                SessionContent(editor: editor, detail: detail)
            } else if editor != nil {
                ContentUnavailableView("Workout deleted", systemImage: "trash")
            } else {
                ProgressView()
            }
        }
        .onAppear {
            if editor == nil { editor = store.makeEditor(sessionID: sessionID) }
        }
    }
}

/// A set waiting for a body weight before it is saved (FR-WL-7).
private struct PendingSet: Identifiable {
    let id = UUID()
    var entryID: UUID
    var reps: Int
    var weightKg: Double
}

private struct SessionContent: View {
    @Bindable var editor: SessionEditor
    var detail: SessionDetail

    @Environment(ExerciseStore.self) private var exercises
    @Environment(\.dismiss) private var dismiss
    @State private var isPickingExercise = false
    @State private var isReordering = false
    @State private var isFinishing = false
    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false
    @State private var hasReachedTimeLimit = false
    @State private var pendingSet: PendingSet?
    @State private var entryToRemove: EntryDetail?

    var body: some View {
        List {
            Section {
                SessionHeader(editor: editor, detail: detail)
            }

            ForEach(detail.entries) { entry in
                Section {
                    if entry.isCardio {
                        CardioEntryRows(editor: editor, entry: entry, isSessionRunning: detail.isRunning)
                    } else {
                        WeightEntryRows(editor: editor, entry: entry) { reps, weightKg in
                            addSet(entryID: entry.id, entry: entry, reps: reps, weightKg: weightKg)
                        }
                    }
                } header: {
                    EntryHeader(name: name(of: entry)) { entryToRemove = entry }
                }
            }

            Section {
                Button {
                    if detail.entries.count >= SessionLimits.maxEntries {
                        editor.message = WorkoutMessage.text(for: RepositoryError.tooManyEntries)
                    } else {
                        isPickingExercise = true
                    }
                } label: {
                    Label("Add exercise", systemImage: "plus")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .listRowSeparator(.hidden)
            }
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .navigationTitle(detail.isRunning
            ? Text("Workout")
            : Text(detail.startedAt, format: .dateTime.day().month().year()))
        .toolbar { toolbar }
        .sheet(isPresented: $isPickingExercise) {
            ExercisePicker { exercise in editor.addEntry(exerciseID: exercise.id) }
        }
        .sheet(isPresented: $isReordering) {
            ReorderEntriesSheet(
                entries: detail.entries.map { (id: $0.id, name: name(of: $0)) },
                onMove: { editor.moveEntries(to: $0) }
            )
        }
        .sheet(isPresented: $isFinishing) {
            FinishSheet(detail: detail, name: name(of:), alreadySavedAs: editor.savedRoutineName) { routineName in
                editor.finish(at: .now, saveAsRoutineNamed: routineName)
            }
        }
        .sheet(isPresented: $hasReachedTimeLimit) {
            TimeLimitSheet(start: detail.startedAt) { end in
                editor.finish(at: end, saveAsRoutineNamed: nil)
            }
        }
        .sheet(item: $pendingSet) { pending in
            BodyWeightSheet { kg in
                guard editor.recordBodyWeight(kg: kg) else { return }
                editor.addSet(entryID: pending.entryID, reps: pending.reps, weightKg: pending.weightKg)
            }
        }
        .confirmationDialog(
            "Delete this workout?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete workout", role: .destructive) {
                let wasRunning = detail.isRunning
                if editor.delete(), !wasRunning { dismiss() }
            }
        } message: {
            Text("Its exercises and sets are deleted too. This cannot be undone.")
        }
        .confirmationDialog(
            "Discard empty workout?",
            isPresented: $isConfirmingDiscard,
            titleVisibility: .visible
        ) {
            Button("Discard workout", role: .destructive) { editor.delete() }
        } message: {
            Text("It has no exercises, so there is nothing to save.")
        }
        .confirmationDialog(
            "Remove this exercise?",
            isPresented: Binding(get: { entryToRemove != nil }, set: { if !$0 { entryToRemove = nil } }),
            titleVisibility: .visible,
            presenting: entryToRemove
        ) { entry in
            Button("Remove \(name(of: entry))", role: .destructive) { editor.deleteEntry(id: entry.id) }
        } message: { _ in
            Text("Its sets are deleted too.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { editor.message != nil }, set: { if !$0 { editor.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let message = editor.message { Text(message) }
        }
        // FR-WL-11: when the stopwatch reaches 24 hours, ask for the real end time.
        .task(id: detail.isRunning ? detail.startedAt : nil) {
            guard detail.isRunning else { return }
            let wait = SessionClock.limitDate(forStart: detail.startedAt).timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            if detail.isEmpty { isConfirmingDiscard = true } else { hasReachedTimeLimit = true }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if detail.isRunning {
            ToolbarItem(placement: .confirmationAction) {
                Button("Finish") { finishTapped() }
                    .prominentButton()
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Reorder exercises", systemImage: "arrow.up.arrow.down") { isReordering = true }
                    .disabled(detail.entries.count < 2)
                Button("Delete workout", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
            }
        }
        #if os(iOS)
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") {
                // Ending the edit moves focus away, which saves the field.
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
        }
        #endif
    }

    /// An empty session is discarded rather than saved, after asking.
    private func finishTapped() {
        if detail.isEmpty { isConfirmingDiscard = true } else { isFinishing = true }
    }

    /// The translated library name when there is one (built-in exercises).
    private func name(of entry: EntryDetail) -> String {
        exercises.exercise(id: entry.exerciseID)?.name ?? entry.exerciseName
    }

    private func addSet(entryID: UUID, entry: EntryDetail, reps: Int, weightKg: Double) {
        if editor.needsBodyWeight(for: entry) {
            pendingSet = PendingSet(entryID: entryID, reps: reps, weightKg: weightKg)
        } else {
            editor.addSet(entryID: entryID, reps: reps, weightKg: weightKg)
        }
    }
}

/// The live stopwatch of a running session, or its editable times once finished.
private struct SessionHeader: View {
    var editor: SessionEditor
    var detail: SessionDetail

    var body: some View {
        if detail.isRunning {
            VStack(spacing: 4) {
                // FR-WL-2: computed from the stored start, refreshed every second.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(verbatim: DurationParts(totalSeconds: SessionClock.elapsed(since: detail.startedAt, now: context.date)).clockText)
                        .font(.system(size: 48, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                }
                Text("Started at \(detail.startedAt, format: .dateTime.hour().minute())")
                    .font(.subheadline)
                    .foregroundStyle(.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        } else if let end = detail.endedAt {
            // FR-WL-3: start and end can be changed afterwards.
            DatePicker("Start", selection: Binding(
                get: { detail.startedAt },
                set: { editor.setTimes(start: $0, end: end) }
            ), in: ...end)
            DatePicker("End", selection: Binding(
                get: { end },
                set: { editor.setTimes(start: detail.startedAt, end: $0) }
            ), in: detail.startedAt...Date.now)
            LabeledContent("Duration") {
                Text(verbatim: DurationParts(totalSeconds: end.timeIntervalSince(detail.startedAt)).clockText)
                    .monospacedDigit()
                    .foregroundStyle(.secondaryText)
            }
        }
    }
}

/// An entry's title, with a button to remove it from the session.
private struct EntryHeader: View {
    var name: String
    var onRemove: () -> Void

    var body: some View {
        HStack {
            Text(verbatim: name)
                .font(.headline)
                // A fixed colour: `.primary` inside a section header is dimmed by the
                // system to about 4.3:1 on the light background, below AA (NFR-9).
                .foregroundStyle(Color.primary)
                .textCase(nil)
            Spacer()
            Menu {
                Button("Remove exercise", systemImage: "trash", role: .destructive, action: onRemove)
            } label: {
                Label("Exercise options", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
                    .gymTapTarget()
            }
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

#Preview {
    NavigationStack { SessionView(sessionID: UUID()) }
        .environment(WorkoutStore.preview)
        .environment(ExerciseStore.preview)
}
