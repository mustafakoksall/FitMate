#if DEBUG
import SwiftUI

/// Debug builds only: fills the separate sample database and shows it in every
/// screen, or goes back to the user's own data.
struct SampleDataSection: View {
    /// Missing in previews, which have their own in-memory data.
    @Environment(AppModel.self) private var model: AppModel?

    var body: some View {
        if let model {
            Section {
                if let progress = model.sampleProgress {
                    ProgressView(value: progress) { Text("Filling the sample database…") }
                } else if model.isShowingSampleData {
                    Button("Back to my data", systemImage: "arrow.uturn.backward") { model.showPersonalData() }
                } else {
                    Button("Fill and show sample data", systemImage: "testtube.2") {
                        Task { await model.showSampleData() }
                    }
                }
                if model.sampleFailed {
                    Text("The sample database could not be filled.")
                        .font(.footnote)
                        .foregroundStyle(.danger)
                }
            } header: {
                SectionHeader("Testing (debug builds only)")
            } footer: {
                Text("Fills a separate test database with 5 years of made-up workouts and measurements. Your own data is not changed, and comes back when you return to it or reopen the app.")
                    .foregroundStyle(.secondaryText)
            }
        }
    }
}

extension View {
    /// Says the data on screen is made up, so no real workout is logged into it.
    @ViewBuilder
    func sampleDataBanner(isShown: Bool) -> some View {
        #if os(macOS)
        // A badge at the foot of the sidebar: the top belongs to the title bar.
        overlay(alignment: .bottomLeading) {
            if isShown {
                SampleDataLabel()
                    .padding(.horizontal, 12)
                    .background(Color.accent, in: .capsule)
                    .padding(20)
                    .allowsHitTesting(false)
            }
        }
        #else
        // A row of its own, so it never covers the navigation bar.
        VStack(spacing: 0) {
            if isShown {
                SampleDataLabel()
                    .frame(maxWidth: .infinity)
                    .background(Color.accent, ignoresSafeAreaEdges: [])
            }
            self
        }
        #endif
    }
}

private struct SampleDataLabel: View {
    var body: some View {
        Label("Sample data", systemImage: "testtube.2")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.onAccent)
            .padding(.vertical, 4)
    }
}
#endif
