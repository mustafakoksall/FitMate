import SwiftUI

/// The Library tab: the body map and every exercise, with create, edit, hide and
/// delete (FR-EX-1 to FR-EX-8).
struct LibraryView: View {
    @Environment(ExerciseStore.self) private var store
    @State private var isCreating = false
    @AppStorage("library.showsBodyMap") private var showsBodyMap = true
    @State private var errorMessage: LocalizedStringResource?

    var body: some View {
        ExerciseList(allowsShowingHidden: true, showsBodyMap: showsBodyMap) { exercise in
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
        #if os(iOS)
        // A small title keeps the first exercises in view under the body map.
        .toolbarTitleDisplayMode(showsBodyMap ? .inline : .automatic)
        #endif
        .navigationDestination(for: UUID.self) { id in
            ExerciseDetailView(exerciseID: id)
        }
        .toolbar {
            ToolbarItem {
                Toggle(isOn: $showsBodyMap.animation()) {
                    Label("Body map", systemImage: "figure.stand")
                }
            }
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
        .environment(ProfileStore.preview)
}
