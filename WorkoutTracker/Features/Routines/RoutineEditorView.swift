import SwiftUI

/// One routine's screen: its exercises in order, each with an optional planned
/// set count (FR-RT-2), and a button to start a workout from it (FR-RT-3).
struct RoutineEditorView: View {
    var routineID: UUID

    @Environment(WorkoutStore.self) private var store
    @State private var editor: RoutineEditor?

    var body: some View {
        Group {
            if let editor, let detail = editor.detail {
                RoutineEditorContent(editor: editor, detail: detail)
            } else if editor != nil {
                ContentUnavailableView("Routine deleted", systemImage: "trash")
            } else {
                ProgressView()
            }
        }
        .onAppear {
            if editor == nil { editor = store.makeRoutineEditor(routineID: routineID) }
        }
    }
}

private struct RoutineEditorContent: View {
    @Bindable var editor: RoutineEditor
    var detail: RoutineDetail

    @Environment(WorkoutStore.self) private var store
    @Environment(ExerciseStore.self) private var exercises
    @State private var isPickingExercise = false
    @State private var isRenaming = false

    var body: some View {
        List {
            Section {
                if detail.items.isEmpty {
                    Text("Add the exercises for this routine. You can plan how many sets to do for each.")
                        .foregroundStyle(.secondaryText)
                }
                ForEach(detail.items) { item in
                    RoutineItemRow(
                        name: name(of: item),
                        item: item,
                        onPlan: { editor.setPlannedSetCount(itemID: item.id, $0) }
                    )
                    .swipeActions {
                        Button("Remove exercise", systemImage: "trash", role: .destructive) {
                            editor.deleteItem(id: item.id)
                        }
                        .tint(.dangerFill)
                    }
                    .contextMenu {
                        Button("Remove exercise", systemImage: "trash", role: .destructive) {
                            editor.deleteItem(id: item.id)
                        }
                    }
                }
                .onMove { source, destination in
                    var ids = detail.items.map(\.id)
                    ids.move(fromOffsets: source, toOffset: destination)
                    editor.moveItems(to: ids)
                }
            } footer: {
                if detail.items.count > 1 {
                    Text("Drag exercises to change their order.")
                        .foregroundStyle(.secondaryText)
                }
            }

            Section {
                Button {
                    if editor.isFull {
                        editor.message = WorkoutMessage.text(for: RepositoryError.tooManyRoutineItems)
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
        .navigationTitle(Text(verbatim: detail.name))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Start workout", systemImage: "play.fill") {
                    store.startSession(routineID: detail.id)
                }
                .disabled(detail.items.isEmpty || store.runningSessionID != nil)
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Rename", systemImage: "pencil") { isRenaming = true }
            }
            #if os(iOS)
            if detail.items.count > 1 {
                ToolbarItem(placement: .secondaryAction) {
                    EditButton()
                }
            }
            #endif
        }
        .sheet(isPresented: $isPickingExercise) {
            ExercisePicker { exercise in editor.addItem(exerciseID: exercise.id) }
        }
        .sheet(isPresented: $isRenaming) {
            RoutineNameSheet(title: "Rename routine", initialName: detail.name, actionTitle: "Save") { name in
                editor.rename(to: name)
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { editor.message != nil }, set: { if !$0 { editor.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let message = editor.message { Text(message) }
        }
    }

    private func name(of item: RoutineItemDetail) -> String {
        exercises.exercise(id: item.exerciseID)?.name ?? item.exerciseName
    }
}

/// One exercise in the routine, with its planned set count for weight exercises.
private struct RoutineItemRow: View {
    var name: String
    var item: RoutineItemDetail
    var onPlan: (Int?) -> Void

    var body: some View {
        HStack {
            Text(verbatim: name)
            Spacer()
            // Cardio has no sets, so it has no set plan.
            if item.exerciseType.isWeight {
                Picker(selection: Binding(get: { item.plannedSetCount }, set: onPlan)) {
                    Text("No plan").tag(Int?.none)
                    ForEach(Array(RoutineRules.plannedSetRange), id: \.self) { count in
                        Text("\(count) sets").tag(Int?.some(count))
                    }
                } label: {
                    Text("Planned sets")
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
        }
        .frame(minHeight: 44)
    }
}

#Preview {
    NavigationStack {
        RoutineEditorView(routineID: (try? PreviewData.routineRepository.summaries().first?.id) ?? UUID())
    }
    .environment(WorkoutStore.preview)
    .environment(ExerciseStore.preview)
}
