import SwiftUI
import UniformTypeIdentifiers

/// Settings (FR-SE-1 to FR-SE-7): units, language, theme, profile and backup.
/// Every change is saved at once.
struct SettingsView: View {
    var body: some View {
        Form {
            GeneralSection()
            ProfileSection()
            BackupSection()
            #if DEBUG
            SampleDataSection()
            #endif
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        #if os(macOS)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        #endif
    }
}

/// Units, language and theme (FR-SE-1 to FR-SE-3).
struct GeneralSection: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings

        Section {
            Picker("Units", selection: $settings.units) {
                ForEach(UnitSystem.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Picker("Language", selection: $settings.language) {
                ForEach(AppLanguage.allCases, id: \.self) { Text(verbatim: $0.nativeName).tag($0) }
            }
            Picker("Theme", selection: Binding(
                get: { settings.theme ?? .light },
                set: { settings.setTheme($0) }
            )) {
                ForEach(AppTheme.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        } header: {
            SectionHeader("General")
        } footer: {
            Text("Your data is always stored in metric units; switching only changes how values are shown and typed. Some text drawn by the system, such as menus and file windows, changes language the next time you open the app.")
                .foregroundStyle(.secondaryText)
        }
    }
}

/// Height, birth date and sex (FR-SE-4). A new height is also saved as a dated
/// height measurement, so past body-fat values keep the height that was true then.
struct ProfileSection: View {
    @Environment(ProfileStore.self) private var store
    @Environment(\.unitSystem) private var units
    @Environment(\.locale) private var locale

    private enum Field: Hashable { case centimetres, feet, inches }

    @FocusState private var focus: Field?
    @State private var centimetres = ""
    @State private var feet = ""
    @State private var inches = ""
    /// The fields as last filled from storage. Unchanged fields keep the stored,
    /// unrounded height (section 6.5).
    @State private var shown: [String] = []
    @State private var problem: LocalizedStringResource?

    var body: some View {
        @Bindable var store = store

        Section {
            LabeledContent("Height") {
                HStack(spacing: 4) {
                    switch units {
                    case .metric:
                        GymNumberField(title: "Height", text: $centimetres, keypad: .decimal, width: 88)
                            .focused($focus, equals: .centimetres)
                        Text(verbatim: UnitText.lengthSymbol(.centimetres, locale: locale))
                            .foregroundStyle(.secondaryText)
                    case .imperial:
                        GymNumberField(title: "Feet", text: $feet, keypad: .whole, width: 56)
                            .focused($focus, equals: .feet)
                        Text("ft").foregroundStyle(.secondaryText)
                        GymNumberField(title: "Inches", text: $inches, keypad: .decimal, width: 72)
                            .focused($focus, equals: .inches)
                        Text("in").foregroundStyle(.secondaryText)
                    }
                }
            }
            // On this row only: modifiers on a whole Section are copied onto every row.
            .onAppear(perform: loadFields)
            .onChange(of: units) { loadFields() }
            .onChange(of: store.values) { if focus == nil { loadFields() } }
            .onChange(of: focus) { old, _ in if old != nil { commitHeight() } }
            .onSubmit(commitHeight)
            #if os(iOS)
            .toolbar {
                // The number pad has no Return key: this ends editing, which saves the height.
                if focus != nil {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { focus = nil }
                    }
                }
            }
            #endif
            .alert(
                "Something went wrong",
                isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                if let message = store.message { Text(message) }
            }
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(.danger)
            }

            if let birthDate = store.values.birthDate {
                DatePicker("Birth date", selection: Binding(
                    get: { birthDate },
                    set: { store.setBirthDate($0) }
                ), in: ProfileRules.birthDateRange(now: .now), displayedComponents: .date)
            } else {
                LabeledContent("Birth date") {
                    Button("Add") { store.setBirthDate(Self.defaultBirthDate) }
                }
            }

            Picker("Sex", selection: Binding(
                get: { store.values.sex },
                set: { store.setSex($0) }
            )) {
                Text("Not set").tag(Sex?.none)
                ForEach(Sex.allCases, id: \.self) { Text($0.label).tag(Sex?.some($0)) }
            }
        } header: {
            SectionHeader("Profile")
        } footer: {
            Text("Sex chooses the body-fat formula and the body map. Changing your height also records it as a measurement dated today.")
                .foregroundStyle(.secondaryText)
        }
    }

    /// Thirty years ago: a starting point for the date picker.
    private static var defaultBirthDate: Date {
        Calendar(identifier: .gregorian).date(byAdding: .year, value: -30, to: .now) ?? .now
    }

    private var fields: [String] { [centimetres, feet, inches] }

    private func loadFields() {
        problem = nil
        if let cm = store.values.heightCm {
            centimetres = UnitText.tenths(cm, locale: locale)
            let parts = FeetAndInches(centimetres: cm)
            feet = "\(parts.feet)"
            inches = UnitText.tenths(parts.inches, locale: locale)
        } else {
            centimetres = ""; feet = ""; inches = ""
        }
        shown = fields
    }

    private func commitHeight() {
        guard fields != shown else { return }
        let parsed = units == .metric
            ? ProfileRules.height(centimetresText: centimetres)
            : ProfileRules.height(feetText: feet, inchesText: inches)
        switch parsed {
        case .success(let cm):
            problem = nil
            if store.setHeight(cm: cm) { loadFields() }
        case .failure(.notNumber):
            if units == .metric {
                problem = "Height must be a number."
            } else {
                problem = "Height: feet must be a whole number, inches a number below 12."
            }
        case .failure(.outOfRange):
            let low = UnitText.height(cm: ProfileRules.heightRangeCm.lowerBound, units, locale: locale)
            let high = UnitText.height(cm: ProfileRules.heightRangeCm.upperBound, units, locale: locale)
            problem = "Height must be between \(low) and \(high)."
        }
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
                        .foregroundStyle(.secondaryText)
                } else {
                    Text("Never").foregroundStyle(.secondaryText)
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
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.warning)
                }
            }
            Button("Export backup…", systemImage: "square.and.arrow.up") {
                startExport(.backup)
            }
            Button("Import backup…", systemImage: "square.and.arrow.down") {
                isImporting = true
            }
        } header: {
            SectionHeader("Backup")
        } footer: {
            Text("A backup is one JSON file with all your data. Keep it somewhere safe, such as iCloud Drive, or use it to move your data to another device.")
                .foregroundStyle(.secondaryText)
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
            SectionHeader("Spreadsheet export")
        } footer: {
            Text("CSV files open in Numbers, Excel and other spreadsheet apps. They can't be imported back; use a backup for that.")
                .foregroundStyle(.secondaryText)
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
        .environment(ProfileStore.preview)
        .appliesAppSettings()
        .environment(AppSettings.preview)
}
