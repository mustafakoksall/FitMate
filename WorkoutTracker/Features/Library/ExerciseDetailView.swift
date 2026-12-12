import SwiftUI

/// One exercise: what it is, and the actions its rules allow (FR-EX-5, FR-EX-6).
struct ExerciseDetailView: View {
    var exerciseID: UUID

    @Environment(ExerciseStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var isEditing = false
    @State private var isConfirmingDelete = false
    @State private var errorMessage: LocalizedStringResource?

    var body: some View {
        if let exercise = store.exercise(id: exerciseID) {
            form(exercise)
        } else {
            // It was just deleted.
            ContentUnavailableView("Exercise not found", systemImage: "questionmark")
        }
    }

    private func form(_ exercise: ExerciseSummary) -> some View {
        Form {
            Section {
                LabeledContent("Type") { Text(exercise.type.label).foregroundStyle(.secondaryText) }
                LabeledContent("Equipment") { Text(exercise.equipment.label).foregroundStyle(.secondaryText) }
                if let activity = exercise.cardioActivity {
                    LabeledContent("Activity") { Text(activity.label).foregroundStyle(.secondaryText) }
                }
            }
            if exercise.type.isWeight {
                Section(titled: "Primary muscles") { muscleList(exercise.primaryMuscles) }
                Section(titled: "Secondary muscles") { muscleList(exercise.secondaryMuscles) }
            } else {
                Section {
                    // FR-EX-7
                    Text("Cardio exercises work no muscle group in the app.")
                        .foregroundStyle(.secondaryText)
                }
            }
            Section {
                Button(exercise.isHidden ? "Unhide exercise" : "Hide exercise",
                       systemImage: exercise.isHidden ? "eye" : "eye.slash") {
                    perform { try store.setHidden(id: exercise.id, !exercise.isHidden) }
                }
                if !exercise.isBuiltIn {
                    Button("Delete exercise", systemImage: "trash", role: .destructive) {
                        isConfirmingDelete = true
                    }
                    .disabled(!exercise.canDelete)
                }
            } footer: {
                Text(footer(for: exercise))
                    .foregroundStyle(.secondaryText)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(exercise.name)
        .toolbar {
            if exercise.canEdit {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { isEditing = true }
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            ExerciseEditorView(editing: exercise)
        }
        .confirmationDialog(
            Text("Delete “\(exercise.name)”?"),
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                perform {
                    if try store.delete(id: exercise.id) { dismiss() }
                }
            }
        } message: {
            Text("This cannot be undone.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let errorMessage { Text(errorMessage) }
        }
    }

    @ViewBuilder
    private func muscleList(_ muscles: [MuscleRegion]) -> some View {
        if muscles.isEmpty {
            Text("None").foregroundStyle(.secondaryText)
        } else {
            ForEach(muscles, id: \.self) { Text($0.label) }
        }
    }

    private func footer(for exercise: ExerciseSummary) -> LocalizedStringResource {
        if exercise.isBuiltIn {
            "Built-in exercises can be hidden but not deleted. Hidden exercises stay in past sessions."
        } else if exercise.isUsed {
            "This exercise is used in logged sessions, so it can only be hidden."
        } else {
            "Hidden exercises no longer appear in lists or the exercise picker."
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = "The change could not be saved."
        }
    }
}

#Preview {
    let store = ExerciseStore.preview
    NavigationStack {
        ExerciseDetailView(exerciseID: store.exercises[0].id)
    }
    .environment(store)
}
