import SwiftUI

/// Creates a custom exercise, or edits one (FR-EX-3, FR-EX-5).
struct ExerciseEditorView: View {
    /// nil creates a new exercise.
    var editing: ExerciseSummary?

    @Environment(ExerciseStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ExerciseDraft()
    @State private var didLoad = false
    @State private var saveFailed = false

    /// How one muscle is used by the exercise, for the per-muscle picker.
    private enum Involvement: Hashable { case none, primary, secondary }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name, prompt: Text("Name").foregroundStyle(.secondaryText))
                }
                Section {
                    Picker("Type", selection: typeSelection) {
                        ForEach(ExerciseType.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .disabled(typeIsLocked)
                    Picker("Equipment", selection: $draft.equipment) {
                        ForEach(Equipment.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if !draft.type.isWeight {
                        Picker("Activity", selection: $draft.cardioActivity) {
                            Text("Choose…").tag(CardioActivity?.none)
                            ForEach(CardioActivity.allCases, id: \.self) {
                                Text($0.label).tag(CardioActivity?.some($0))
                            }
                        }
                    }
                } footer: {
                    if typeIsLocked {
                        Text("This exercise is used in logged sessions, so its type cannot change.")
                            .foregroundStyle(.secondaryText)
                    }
                }
                if draft.type.isWeight {
                    Section {
                        ForEach(MuscleRegion.allCases, id: \.self) { muscle in
                            Picker(selection: involvement(of: muscle)) {
                                Text("Not used").tag(Involvement.none)
                                Text("Primary").tag(Involvement.primary)
                                Text("Secondary").tag(Involvement.secondary)
                            } label: {
                                Text(muscle.label)
                            }
                        }
                    } header: {
                        SectionHeader("Muscles")
                    } footer: {
                        Text("Choose at least one primary muscle.")
                            .foregroundStyle(.secondaryText)
                    }
                }
                if !visibleProblems.isEmpty {
                    Section {
                        ForEach(visibleProblems, id: \.self) { problem in
                            Label { Text(message(for: problem)) } icon: {
                                Image(systemName: "exclamationmark.triangle")
                            }
                            .foregroundStyle(.danger)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(editing == nil ? "New exercise" : "Edit exercise")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!problems.isEmpty)
                }
            }
            .alert("Something went wrong", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("The change could not be saved.")
            }
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            if let editing { draft = ExerciseDraft(editing) }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    /// FR-EX-6: a used exercise keeps its type, so its history stays valid.
    private var typeIsLocked: Bool { editing?.isUsed ?? false }

    private var problems: [ExerciseDraft.Problem] {
        draft.problems(otherNames: store.otherNames(excluding: editing?.id))
    }

    /// An empty name only disables Save; it is not shown as an error.
    private var visibleProblems: [ExerciseDraft.Problem] {
        problems.filter { $0 != .emptyName }
    }

    private func message(for problem: ExerciseDraft.Problem) -> LocalizedStringResource {
        switch problem {
        case .emptyName: "Enter a name."
        case .duplicateName: "An exercise with this name already exists."
        case .noPrimaryMuscle: "Choose at least one primary muscle."
        case .noCardioActivity: "Choose the cardio activity."
        }
    }

    /// Changing the type in the picker also suggests matching equipment;
    /// the user can still pick another.
    private var typeSelection: Binding<ExerciseType> {
        Binding {
            draft.type
        } set: { newType in
            draft.type = newType
            switch newType {
            case .bodyweight: draft.equipment = .bodyweight
            case .cardio: draft.equipment = .other
            case .freeWeight: if draft.equipment == .bodyweight { draft.equipment = .barbell }
            }
        }
    }

    private func involvement(of muscle: MuscleRegion) -> Binding<Involvement> {
        Binding {
            if draft.primaryMuscles.contains(muscle) { return .primary }
            if draft.secondaryMuscles.contains(muscle) { return .secondary }
            return .none
        } set: { newValue in
            draft.primaryMuscles.remove(muscle)
            draft.secondaryMuscles.remove(muscle)
            switch newValue {
            case .none: break
            case .primary: draft.primaryMuscles.insert(muscle)
            case .secondary: draft.secondaryMuscles.insert(muscle)
            }
        }
    }

    private func save() {
        do {
            if let editing {
                try store.update(id: editing.id, with: draft)
            } else {
                try store.create(draft)
            }
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}

#Preview {
    ExerciseEditorView(editing: nil)
        .environment(ExerciseStore.preview)
}
