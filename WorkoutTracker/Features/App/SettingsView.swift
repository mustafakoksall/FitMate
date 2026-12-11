import SwiftUI

/// Settings (FR-SE-*). A placeholder until units, language, theme,
/// profile and backup are built.
struct SettingsView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Settings", systemImage: "gearshape")
        } description: {
            Text("Coming soon.")
        }
        .navigationTitle("Settings")
        #if os(macOS)
        .frame(width: 420, height: 280)
        #endif
    }
}

#Preview {
    SettingsView()
}
