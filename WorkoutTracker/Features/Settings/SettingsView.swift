import SwiftUI
import UniformTypeIdentifiers

/// Settings (FR-SE-*). Backup is built (FR-SE-5 to FR-SE-7); units, language,
/// theme and profile are added in a later step.
struct SettingsView: View {
    var body: some View {
        Form {
            BackupSection()
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        #if os(macOS)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        #endif
    }
}

/// Last backup date and reminder, JSON backup export and import, and CSV export.
struct BackupSection: View {
    @Environment(BackupStore.self) private var store

    /// The file being saved. Kept until the save panel reports back, because the
    /// result handler needs its kind; closing the panel only clears `isExporting`.
    @State private var exportFile: ExportFile?
    @State private var isExporting = false
    @State private var isImporting = false

    var body: some View {
        @Bindable var store = store

        Section {
            LabeledContent("Last backup") {
                if let date = store.lastBackupAt {
                    Text(date, format: .dateTime.day().month(.wide).year())
                } else {
                    Text("Never")
                }
            }
            if store.isReminderDue() {
                Label {
                    if store.lastBackupAt == nil {
                        Text("You haven't made a backup yet. Export one to keep your data safe.")
                    } else {
                        Text("Your last backup is more than 14 days old. Export a new one to keep your data safe.")
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            Button("Export backup…", systemImage: "square.and.arrow.up") {
                startExport(.backup)
            }
            Button("Import backup…", systemImage: "square.and.arrow.down") {
                isImporting = true
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("A backup is one JSON file with all your data. Keep it somewhere safe, such as iCloud Drive, or use it to move your data to another device.")
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): store.readImport(from: url)
            case .failure: store.message = "The file could not be opened."
            }
        }

        Section {
            Button("Export sessions as CSV…", systemImage: "tablecells") {
                startExport(.sessionsCSV)
            }
            Button("Export measurements as CSV…", systemImage: "tablecells") {
                startExport(.measurementsCSV)
            }
        } header: {
            Text("Spreadsheet export")
        } footer: {
            Text("CSV files open in Numbers, Excel and other spreadsheet apps. They can't be imported back; use a backup for that.")
        }
        // One exporter for all three files: SwiftUI shows only one per view.
        .fileExporter(
            isPresented: $isExporting,
            document: exportFile,
            contentType: exportFile?.contentType ?? .json,
            defaultFilename: exportFile?.name
        ) { result in
            if let kind = exportFile?.kind {
                store.exportFinished(kind, result: result)
            }
            exportFile = nil
        }
        .alert(
            "Replace all data?",
            isPresented: Binding(get: { store.pendingImport != nil }, set: { if !$0 { store.pendingImport = nil } }),
            presenting: store.pendingImport
        ) { _ in
            Button("Replace all data", role: .destructive) { store.confirmImport() }
            Button("Cancel", role: .cancel) { store.pendingImport = nil }
        } message: { pending in
            Text("Backup date: \(pending.backup.exportedAt, format: .dateTime.day().month(.wide).year())\nWorkouts: \(pending.backup.sessions.count)\nMeasurements: \(pending.backup.measurements.count)\n\nImporting it replaces all your current data, including exercises, routines and your profile. This can't be undone.")
        }
        .alert(
            "Backup",
            isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })
        ) {
            Button("OK") { store.message = nil }
        } message: {
            if let message = store.message { Text(message) }
        }
    }

    private func startExport(_ kind: BackupStore.ExportKind) {
        // A second tap while the panel is opening would swap the file under it.
        guard !isExporting, let file = store.makeExport(kind) else { return }
        exportFile = file
        isExporting = true
    }
}

#Preview {
    SettingsView()
        .environment(BackupStore.preview)
}
