import SwiftUI

/// The app shell. iPhone: a tab bar, with Settings behind a gear button.
/// Mac: a sidebar; Settings is the standard Settings window (see MyApp).
struct RootView: View {
    @Environment(AppSettings.self) private var settings

    #if os(iOS)
    @State private var selection: AppSection = .workout
    @State private var isShowingSettings = false

    var body: some View {
        TabView(selection: $selection) {
            ForEach(AppSection.allCases) { section in
                Tab(value: section) {
                    NavigationStack {
                        SectionView(section: section)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button("Settings", systemImage: "gearshape") {
                                        isShowingSettings = true
                                    }
                                }
                            }
                    }
                    // Navigation bars keep a title they already drew; a fresh stack
                    // per language redraws them in the new one (FR-SE-2).
                    .id(settings.language)
                } label: {
                    Label { Text(section.title) } icon: { Image(systemName: section.systemImage) }
                }
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { isShowingSettings = false }
                        }
                    }
            }
            .id(settings.language)
            // A sheet is its own presentation: give it the theme and language too.
            .appliesAppSettings()
        }
    }
    #else
    @State private var selection: AppSection? = .workout

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { section in
                NavigationLink(value: section) {
                    Label { Text(section.title) } icon: { Image(systemName: section.systemImage) }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            NavigationStack {
                SectionView(section: selection ?? .workout)
            }
            // A fresh stack per section, so Library's pushed screens don't leak into
            // others, and per language, so titles are redrawn in it (FR-SE-2).
            .id(StackID(section: selection, language: settings.language))
        }
    }
    #endif
}

#if os(macOS)
private struct StackID: Hashable {
    var section: AppSection?
    var language: AppLanguage
}
#endif

/// The screen for one section. Stats is a placeholder for now.
struct SectionView: View {
    var section: AppSection

    var body: some View {
        switch section {
        case .workout:
            WorkoutHomeView()
        case .library:
            LibraryView()
        case .body:
            BodySectionView()
        case .calendar:
            CalendarView()
        default:
            PlaceholderView(section: section)
        }
    }
}

struct PlaceholderView: View {
    var section: AppSection

    var body: some View {
        ContentUnavailableView {
            Label { Text(section.title) } icon: { Image(systemName: section.systemImage) }
        } description: {
            Text("Coming soon.")
                .foregroundStyle(.secondaryText)
        }
        .navigationTitle(Text(section.title))
    }
}

#Preview {
    RootView()
        .environment(ExerciseStore.preview)
        .environment(WorkoutStore.preview)
        .environment(BackupStore.preview)
        .environment(ProfileStore.preview)
        .environment(BodyStore.preview)
        .environment(CalendarStore.preview)
        .appliesAppSettings()
        .environment(AppSettings.preview)
}
