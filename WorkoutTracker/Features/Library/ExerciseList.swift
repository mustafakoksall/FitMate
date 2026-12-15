import SwiftUI

/// The searchable, filterable exercise list (FR-EX-4, FR-EX-7, FR-EX-8).
///
/// It is shared by the Library tab and the exercise picker: the caller decides
/// what a row does by passing `row`, e.g. a NavigationLink in the library or
/// a Button that picks the exercise in a workout.
struct ExerciseList<Row: View>: View {
    /// Shows the "Show hidden" switch, so hidden exercises can be found and unhidden.
    var allowsShowingHidden = false
    /// Shows the body map: above the list on iPhone, beside it where there is width.
    var showsBodyMap = false
    @ViewBuilder var row: (ExerciseSummary) -> Row

    @Environment(ExerciseStore.self) private var store
    @Environment(\.locale) private var locale
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #endif
    @State private var query = ExerciseQuery()
    @State private var mapOptions = BodyMapOptions()

    /// Switches plus a figure of 440 pt: the size at which thin regions have
    /// room for a fingertip (NFR-5).
    private static var mapHeight: CGFloat { 484 }

    /// Mac windows and an iPhone on its side are too low to stack map and list.
    private var isSideBySide: Bool {
        #if os(iOS)
        verticalSizeClass == .compact
        #else
        true
        #endif
    }

    /// Above the list, the map steps aside while searching, so matches stay in view.
    private var showsMapInList: Bool {
        showsBodyMap && !isSideBySide && query.searchText.isEmpty
    }

    var body: some View {
        HStack(spacing: 0) {
            if showsBodyMap && isSideBySide {
                sideMap
                    .frame(maxWidth: 340)
                Divider()
            }
            list
        }
        .searchable(text: $query.searchText, prompt: Text("Search exercises"))
        .onAppear { store.reload() }
    }

    private var bodyMap: some View {
        BodyMapView(
            selection: Binding(get: { query.muscle }, set: { query.selectOnBodyMap($0) }),
            options: $mapOptions
        )
    }

    /// The map beside the list. A Mac window fits the whole figure; an iPhone on
    /// its side is too low, so there it stays big enough to tap and scrolls.
    private var sideMap: some View {
        #if os(iOS)
        ScrollView {
            bodyMap
                .frame(height: Self.mapHeight)
                .padding()
        }
        .background(Color(.systemGroupedBackground))
        #else
        bodyMap
            .padding()
        #endif
    }

    private var list: some View {
        let content = store.content(for: query)
        return List {
            if showsMapInList {
                Section {
                    bodyMap
                        .frame(height: Self.mapHeight)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                }
                #if os(iOS)
                // Leaves more room for the first exercises under the figure.
                .listSectionSpacing(0)
                #endif
            }
            if !content.recent.isEmpty {
                Section(titled: "Recent") {
                    rows(content.recent)
                }
            }
            if let muscle = query.muscle {
                // FR-EX-2: primary muscles first.
                let name = String(localized: muscle.label, in: locale)
                let primary = content.all.filter { $0.primaryMuscles.contains(muscle) }
                let secondary = content.all.filter { !$0.primaryMuscles.contains(muscle) }
                if !primary.isEmpty {
                    Section(titled: "Primary: \(name)") { rows(primary) }
                }
                if !secondary.isEmpty {
                    Section(titled: "Secondary: \(name)") { rows(secondary) }
                }
            } else if content.recent.isEmpty && !showsMapInList {
                rows(content.all)
            } else if !content.all.isEmpty {
                Section(titled: "All exercises") { rows(content.all) }
            }
            if content.all.isEmpty && showsMapInList {
                noExercises
                    .listRowBackground(Color.clear)
            }
        }
        .overlay {
            if content.all.isEmpty && !showsMapInList {
                if query.searchText.isEmpty {
                    noExercises
                } else {
                    ContentUnavailableView.search(text: query.searchText)
                }
            }
        }
        .safeAreaBar(edge: .top) {
            ExerciseFilterBar(query: $query, allowsShowingHidden: allowsShowingHidden)
        }
    }

    private func rows(_ exercises: [ExerciseSummary]) -> some View {
        ForEach(exercises) { row($0) }
    }

    private var noExercises: some View {
        ContentUnavailableView("No exercises", systemImage: "dumbbell",
                               description: Text("No exercise matches these filters.").foregroundStyle(.secondaryText))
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
