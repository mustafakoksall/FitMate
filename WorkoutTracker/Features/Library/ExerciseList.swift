import SwiftUI

/// The searchable, filterable exercise list (FR-EX-4, FR-EX-7, FR-EX-8).
///
/// It is shared by the Library tab and the exercise picker: the caller decides
/// what a row does by passing `row`, e.g. a NavigationLink in the library or
/// a Button that picks the exercise in a workout.
struct ExerciseList<Row: View>: View {
    /// Shows the "Show hidden" switch, so hidden exercises can be found and unhidden.
    var allowsShowingHidden = false
    @ViewBuilder var row: (ExerciseSummary) -> Row

    @Environment(ExerciseStore.self) private var store
    @State private var query = ExerciseQuery()

    var body: some View {
        let content = store.content(for: query)
        List {
            if content.recent.isEmpty {
                ForEach(content.all) { exercise in
                    row(exercise)
                }
            } else {
                Section(titled: "Recent") {
                    ForEach(content.recent) { exercise in
                        row(exercise)
                    }
                }
                Section(titled: "All exercises") {
                    ForEach(content.all) { exercise in
                        row(exercise)
                    }
                }
            }
        }
        .overlay {
            if content.all.isEmpty {
                if query.searchText.isEmpty {
                    ContentUnavailableView("No exercises", systemImage: "dumbbell",
                                           description: Text("No exercise matches these filters.").foregroundStyle(.secondaryText))
                } else {
                    ContentUnavailableView.search(text: query.searchText)
                }
            }
        }
        .searchable(text: $query.searchText, prompt: Text("Search exercises"))
        .safeAreaBar(edge: .top) {
            ExerciseFilterBar(query: $query, allowsShowingHidden: allowsShowingHidden)
        }
        .onAppear { store.reload() }
    }
}

/// One row: name, then type details and main muscles.
struct ExerciseRow: View {
    var exercise: ExerciseSummary

    @Environment(\.locale) private var locale

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
            }
            Spacer()
            if exercise.isHidden {
                Image(systemName: "eye.slash")
                    .foregroundStyle(.secondaryText)
                    .accessibilityLabel(Text("Hidden"))
            }
        }
        .contentShape(Rectangle())
        .opacity(exercise.isHidden ? 0.6 : 1)
    }

    private var detail: String {
        var parts: [String] = []
        // Cardio exercises mostly use "Other" equipment; showing it adds nothing.
        if !(exercise.type == .cardio && exercise.equipment == .other) {
            parts.append(String(localized: exercise.equipment.label, in: locale))
        }
        if let activity = exercise.cardioActivity, String(localized: activity.label, in: locale) != exercise.name {
            parts.append(String(localized: activity.label, in: locale))
        } else if exercise.type == .cardio {
            parts.append(String(localized: ExerciseType.cardio.label, in: locale))
        }
        parts += exercise.primaryMuscles.map { String(localized: $0.label, in: locale) }
        return parts.formatted(.list(type: .and, width: .narrow).locale(locale))
    }
}

/// The equipment, type and muscle menus above the list (FR-EX-4).
struct ExerciseFilterBar: View {
    @Binding var query: ExerciseQuery
    var allowsShowingHidden: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterMenu(
                    title: "Equipment",
                    selection: $query.equipment,
                    options: Equipment.allCases,
                    label: \.label
                )
                // Choosing Cardio here is the Cardio filter (FR-EX-7).
                filterMenu(
                    title: "Type",
                    selection: $query.type,
                    options: ExerciseType.allCases,
                    label: \.label
                )
                filterMenu(
                    title: "Muscle",
                    selection: $query.muscle,
                    options: MuscleRegion.allCases,
                    label: \.label
                )
                if allowsShowingHidden {
                    Toggle(isOn: $query.includeHidden) {
                        Label("Show hidden", systemImage: "eye")
                    }
                    .toggleStyle(.button)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if query.isFiltering || query.includeHidden {
                    Button("Clear") {
                        let search = query.searchText
                        query = ExerciseQuery()
                        query.searchText = search
                    }
                    .controlSize(.small)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
    }

    /// A menu chip: shows "Equipment" when off, or the chosen value when on.
    private func filterMenu<Option: Hashable>(
        title: LocalizedStringResource,
        selection: Binding<Option?>,
        options: [Option],
        label: KeyPath<Option, LocalizedStringResource>
    ) -> some View {
        Menu {
            Picker(selection: selection) {
                Text("All").tag(Option?.none)
                ForEach(options, id: \.self) { option in
                    Text(option[keyPath: label]).tag(Option?.some(option))
                }
            } label: {
                Text(title)
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(selection.wrappedValue.map { $0[keyPath: label] } ?? title)
                Image(systemName: "chevron.down")
                    .imageScale(.small)
            }
        }
        .buttonStyle(.bordered)
        .tint(selection.wrappedValue == nil ? Color.secondaryText : Color.accent)
        .controlSize(.small)
        .fixedSize()
    }
}

#Preview {
    NavigationStack {
        ExerciseList { ExerciseRow(exercise: $0) }
    }
    .environment(ExerciseStore.preview)
}
