import SwiftUI

/// Picks one exercise, e.g. to add it to a session or routine (FR-EX-8).
/// Uses the same list as the Library, without hidden exercises or editing.
struct ExercisePicker: View {
    var onPick: (ExerciseSummary) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ExerciseList { exercise in
                Button {
                    onPick(exercise)
                    dismiss()
                } label: {
                    ExerciseRow(exercise: exercise)
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("Add exercise")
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
}

#Preview {
    ExercisePicker { _ in }
        .environment(ExerciseStore.preview)
}
