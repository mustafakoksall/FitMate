import SwiftUI

/// Opens one session's screen from the list of past sessions.
struct SessionRoute: Hashable, Identifiable {
    var id: UUID
}

/// The Workout tab. While a session runs it shows that session straight away,
/// also after the app was quit and opened again (FR-WL-10). Otherwise it offers
/// to start one and lists past sessions. The store is already up to date when
/// this opens: every change to a workout goes through it.
struct WorkoutHomeView: View {
    @Environment(WorkoutStore.self) private var store
    @State private var isLoggingPastSession = false
    @State private var openedSession: SessionRoute?
    @State private var sessionToDelete: SessionSummary?
    @State private var isShowingRoutines = false

    var body: some View {
        Group {
            if let runningID = store.runningSessionID {
                SessionView(sessionID: runningID)
                    .id(runningID)
            } else {
                home
            }
        }
        .navigationDestination(item: $openedSession) { route in
            SessionView(sessionID: route.id)
        }
        .navigationDestination(isPresented: $isShowingRoutines) {
            RoutinesView()
        }
        // Starting a workout from Routines goes straight to the running session.
        .onChange(of: store.runningSessionID) { _, runningID in
            if runningID != nil { isShowingRoutines = false }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { store.message != nil }, set: { if !$0 { store.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let message = store.message { Text(message) }
        }
    }

    private var home: some View {
        List {
            Section {
                Button {
                    store.startSession()
                } label: {
                    Label("Start workout", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .prominentButton()
                .listRowSeparator(.hidden)

                Menu {
                    if store.routines.isEmpty {
                        Text("No routines yet")
                    }
                    ForEach(store.routines) { routine in
                        Button(routine.name) { store.startSession(routineID: routine.id) }
                    }
                } label: {
                    Label("Start from routine", systemImage: "list.bullet.rectangle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .listRowSeparator(.hidden)

                Button {
                    isShowingRoutines = true
                } label: {
                    Label("Routines", systemImage: "square.stack.3d.up")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .listRowSeparator(.hidden)

                Button {
                    isLoggingPastSession = true
                } label: {
                    Label("Log past workout", systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .listRowSeparator(.hidden)
            }

            Section(titled: "Past workouts") {
                if store.finished.isEmpty {
                    Text("Finished workouts appear here.")
                        .foregroundStyle(.secondaryText)
                }
                ForEach(store.finished) { session in
                    Button {
                        openedSession = SessionRoute(id: session.id)
                    } label: {
                        SessionSummaryRow(session: session)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            sessionToDelete = session
                        }
                        .tint(.dangerFill)
                    }
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            sessionToDelete = session
                        }
                    }
                }
            }
        }
        .navigationTitle("Workout")
        .sheet(isPresented: $isLoggingPastSession) {
            PastSessionSheet { start, end in
                if let id = store.logPastSession(start: start, end: end) {
                    openedSession = SessionRoute(id: id)
                }
            }
        }
        .confirmationDialog(
            "Delete this workout?",
            isPresented: Binding(get: { sessionToDelete != nil }, set: { if !$0 { sessionToDelete = nil } }),
            titleVisibility: .visible,
            presenting: sessionToDelete
        ) { session in
            Button("Delete workout", role: .destructive) { store.deleteSession(id: session.id) }
        } message: { _ in
            Text("Its exercises and sets are deleted too. This cannot be undone.")
        }
    }
}

/// One past session: date, length and size.
struct SessionSummaryRow: View {
    var session: SessionSummary

    @Environment(\.locale) private var locale

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.startedAt, format: .dateTime.weekday(.wide).day().month().year())
                    .font(.headline)
                Text(verbatim: "\(String(localized: "\(session.entryCount) exercises", in: locale)) · \(String(localized: "\(session.setCount) sets", in: locale))")
                    .font(.subheadline)
                    .foregroundStyle(.secondaryText)
            }
            Spacer()
            if let end = session.endedAt {
                Text(verbatim: DurationParts(totalSeconds: end.timeIntervalSince(session.startedAt)).clockText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondaryText)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

#Preview {
    NavigationStack { WorkoutHomeView() }
        .environment(WorkoutStore.preview)
        .environment(ExerciseStore.preview)
        .appliesAppSettings()
        .environment(AppSettings.preview)
}
