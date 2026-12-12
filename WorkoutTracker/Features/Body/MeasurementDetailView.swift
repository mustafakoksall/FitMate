import SwiftUI

/// One measurement record (FR-BM-1 to FR-BM-4): its date and time, every value
/// it holds in the user's units, and its body-fat estimate. It can be edited
/// and deleted here, also when opened from the calendar (A-1).
struct MeasurementDetailView: View {
    var measurementID: UUID

    @Environment(BodyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.unitSystem) private var units
    @State private var isEditing = false
    @State private var recordToDelete: MeasurementValues?

    var body: some View {
        Group {
            if let record = store.record(id: measurementID) {
                content(record)
            } else {
                ContentUnavailableView("Measurement deleted", systemImage: "trash")
            }
        }
        .onAppear { store.reload() }
        .bodyStoreAlert(store)
    }

    private func content(_ record: MeasurementValues) -> some View {
        Form {
            Section {
                LabeledContent("Date and time") {
                    Text(record.takenAt, format: .dateTime.day().month(.wide).year().hour().minute())
                        .foregroundStyle(.secondaryText)
                }
            }

            values(record, fields: [.weight, .height], title: "General")
            values(record, fields: MeasurementField.torso, title: "Torso")
            values(record, fields: MeasurementLimb.allCases.flatMap { [$0.left, $0.right] }, title: "Limbs")

            if let estimate = store.estimate(for: record) {
                Section {
                    BodyFatRows(estimate: estimate)
                } header: {
                    SectionHeader("Body fat")
                } footer: {
                    Text("Calculated, never typed. Missing inputs come from your latest earlier measurements; height from the latest height on or before this date.")
                        .foregroundStyle(.secondaryText)
                }
            }

            Section {
                Button("Delete measurement", systemImage: "trash", role: .destructive) {
                    recordToDelete = record
                }
                .foregroundStyle(.danger)
                .frame(minHeight: 44)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text(record.takenAt, format: .dateTime.day().month().year()))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { isEditing = true }
            }
        }
        .sheet(isPresented: $isEditing) {
            MeasurementEditorView(original: record)
        }
        .deleteMeasurementDialog(record: $recordToDelete) { value in
            store.delete(id: value.id)
            dismiss()
        }
    }

    @ViewBuilder
    private func values(_ record: MeasurementValues, fields: [MeasurementField], title: LocalizedStringKey) -> some View {
        let filled = fields.filter { record[$0] != nil }
        if !filled.isEmpty {
            Section(titled: title) {
                ForEach(filled, id: \.self) { field in
                    if let value = record[field] {
                        LabeledContent {
                            Text(verbatim: UnitText.measurement(value, field, units, locale: locale))
                                .monospacedDigit()
                                .foregroundStyle(.secondaryText)
                        } label: {
                            Text(field.label)
                        }
                    }
                }
            }
        }
    }
}

#Preview {
    NavigationStack { MeasurementDetailView(measurementID: UUID()) }
        .environment(BodyStore.preview)
        .appliesAppSettings()
        .environment(AppSettings.preview)
}
