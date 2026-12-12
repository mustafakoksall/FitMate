import SwiftUI

/// Opens one routine's screen.
struct RoutineRoute: Hashable, Identifiable {
    var id: UUID
}

/// What the routine name sheet is asked to do.
enum RoutineNameRequest: Identifiable {
    case create
    case rename(RoutineSummary)
    case duplicate(RoutineSummary)

    var id: String {
        switch self {
        case .create: "create"
        case .rename(let routine): "rename-\(routine.id)"
        case .duplicate(let routine): "duplicate-\(routine.id)"
        }
    }
}

/// Every routine, in the user's order (FR-RT-1): create, open, rename,
/// reorder, duplicate, delete, and start a workout from one (FR-RT-3).
struct RoutinesView: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var openedRoutine: RoutineRoute?
    @State private var nameRequest: RoutineNameRequest?
    @State private var routineToDelete: RoutineSummary?

    var body: some View {
        Group {
            if store.routines.isEmpty {
                ContentUnavailableView {
                    Label("No routines yet", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("A routine is a list of exercises you do often. Start a workout from it to skip adding them one by one.")
                        .foregroundStyle(.secondaryText)
                } actions: {
                    Button("New routine") { nameRequest = .create }
                        .prominentButton()
                }
            } else {
                list
            }
        }
        .navigationTitle("Routines")
        .navigationDestination(item: $openedRoutine) { route in
            RoutineEditorView(routineID: route.id)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New routine", systemImage: "plus") { nameRequest = .create }
            }
            #if os(iOS)
            if !store.routines.isEmpty {
                ToolbarItem(placement: .secondaryAction) {
                    EditButton()
                }
            }
            #endif
        }
        .sheet(item: $nameRequest) { request in
            nameSheet(for: request)
        }
        .confirmationDialog(
            "Delete this routine?",
            isPresented: Binding(get: { routineToDelete != nil }, set: { if !$0 { routineToDelete = nil } }),
            titleVisibility: .visible,
            presenting: routineToDelete
        ) { routine in
            Button("Delete routine", role: .destructive) { store.deleteRoutine(id: routine.id) }
        } message: { _ in
            Text("Past workouts started from it are not changed.")
        }
        .onAppear { store.reload() }
    }

    private var list: some View {
        List {
            ForEach(store.routines) { routine in
                Button {
                    openedRoutine = RoutineRoute(id: routine.id)
                } label: {
                    RoutineRow(routine: routine)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        routineToDelete = routine
                    }
                    .tint(.dangerFill)
                    Button("Duplicate", systemImage: "plus.square.on.square") {
                        nameRequest = .duplicate(routine)
                    }
                    .tint(.neutralFill)
                }
                .swipeActions(edge: .leading) {
                    Button("Start workout", systemImage: "play.fill") {
                        store.startSession(routineID: routine.id)
                    }
                    .tint(.accent)
                    .disabled(routine.itemCount == 0)
                }
                .contextMenu {
                    Button("Start workout", systemImage: "play.fill") {
                        store.startSession(routineID: routine.id)
                    }
                    .disabled(routine.itemCount == 0)
                    Button("Rename", systemImage: "pencil") { nameRequest = .rename(routine) }
                    Button("Duplicate", systemImage: "plus.square.on.square") { nameRequest = .duplicate(routine) }
                    Divider()
                    Button("Delete", systemImage: "trash", role: .destructive) { routineToDelete = routine }
                }
            }
            .onMove { source, destination in
                var ids = store.routines.map(\.id)
                ids.move(fromOffsets: source, toOffset: destination)
                store.moveRoutines(to: ids)
            }
        }
    }

    @ViewBuilder
    private func nameSheet(for request: RoutineNameRequest) -> some View {
        switch request {
        case .create:
            RoutineNameSheet(title: "New routine", initialName: "", actionTitle: "Create") { name in
                guard let id = store.createRoutine(name: name) else { return false }
                openedRoutine = RoutineRoute(id: id)
                return true
            }
        case .rename(let routine):
            RoutineNameSheet(title: "Rename routine", initialName: routine.name, actionTitle: "Save") { name in
                store.renameRoutine(id: routine.id, to: name)
            }
        case .duplicate(let routine):
            RoutineNameSheet(
                title: "Duplicate routine",
                initialName: String(localized: "\(routine.name) copy", in: locale),
                actionTitle: "Duplicate"
            ) { name in
                store.duplicateRoutine(id: routine.id, name: name)
            }
        }
    }
}

/// One routine: its name and how many exercises it holds.
struct RoutineRow: View {
    var routine: RoutineSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: routine.name)
                .font(.headline)
            Text("\(routine.itemCount) exercises")
                .font(.subheadline)
                .foregroundStyle(.secondaryText)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

#Preview {
    NavigationStack { RoutinesView() }
        .environment(WorkoutStore.preview)
        .environment(ExerciseStore.preview)
}
