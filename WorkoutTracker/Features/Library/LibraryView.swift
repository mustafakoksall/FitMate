import SwiftUI

/// The Library tab: every exercise, with create, edit, hide and delete (FR-EX-3 to FR-EX-8).
struct LibraryView: View {
    @Environment(ExerciseStore.self) private var store
    @State private var isCreating = false
    @State private var errorMessage: LocalizedStringResource?

    var body: some View {
        ExerciseList(allowsShowingHidden: true) { exercise in
            NavigationLink(value: exercise.id) {
                ExerciseRow(exercise: exercise)
            }
            .swipeActions {
                Button(exercise.isHidden ? "Unhide" : "Hide",
                       systemImage: exercise.isHidden ? "eye" : "eye.slash") {
                    do {
                        try store.setHidden(id: exercise.id, !exercise.isHidden)
                    } catch {
                        errorMessage = "The change could not be saved."
                    }
                }
                .tint(.neutralFill)
            }
        }
        .navigationTitle("Library")
        .navigationDestination(for: UUID.self) { id in
            ExerciseDetailView(exerciseID: id)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New exercise", systemImage: "plus") { isCreating = true }
            }
        }
        .sheet(isPresented: $isCreating) {
            ExerciseEditorView(editing: nil)
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let errorMessage { Text(errorMessage) }
        }
    }
}

#Preview {
    NavigationStack { LibraryView() }
        .environment(ExerciseStore.preview)
}
