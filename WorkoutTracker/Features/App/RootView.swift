import SwiftUI

/// The app shell. iPhone: a tab bar, with Settings behind a gear button.
/// Mac: a sidebar; Settings is the standard Settings window (see MyApp).
struct RootView: View {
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
            // A fresh stack per section, so Library's pushed screens don't leak into others.
            .id(selection)
        }
    }
    #endif
}

/// The screen for one section. Calendar, Body and Stats are placeholders for now.
struct SectionView: View {
    var section: AppSection

    var body: some View {
        switch section {
        case .workout:
            WorkoutHomeView()
        case .library:
            LibraryView()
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
        }
        .navigationTitle(Text(section.title))
    }
}

#Preview {
    RootView()
        .environment(ExerciseStore.preview)
        .environment(WorkoutStore.preview)
        .environment(BackupStore.preview)
}
