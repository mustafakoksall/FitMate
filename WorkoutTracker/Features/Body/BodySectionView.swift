import SwiftUI

/// Opens one measurement record's screen.
struct MeasurementRoute: Hashable, Identifiable {
    var id: UUID
}

/// The Body tab (FR-BM-1 to FR-BM-4): today's body-fat estimate, a button to
/// record measurements, and every record, newest first.
struct BodySectionView: View {
    @Environment(BodyStore.self) private var store
    @State private var isAdding = false
    @State private var opened: MeasurementRoute?
    @State private var recordToDelete: MeasurementValues?

    var body: some View {
        List {
            Section(titled: "Today") {
                BodyFatRows(estimate: store.currentEstimate())
            }

            Section {
                Button {
                    isAdding = true
                } label: {
                    Label("Add measurement", systemImage: "plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .prominentButton()
                .listRowSeparator(.hidden)
            }

            Section(titled: "Measurements") {
                if store.records.isEmpty {
                    Text("Recorded measurements appear here. Fill in any of them: each record keeps its own date and time.")
                        .foregroundStyle(.secondaryText)
                }
                ForEach(store.records) { record in
                    Button {
                        opened = MeasurementRoute(id: record.id)
                    } label: {
                        MeasurementRow(record: record, estimate: store.estimate(for: record))
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            recordToDelete = record
                        }
                        .tint(.dangerFill)
                    }
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            recordToDelete = record
                        }
                    }
                }
            }
        }
        .navigationTitle("Body")
        .navigationDestination(item: $opened) { route in
            MeasurementDetailView(measurementID: route.id)
        }
        .sheet(isPresented: $isAdding) {
            MeasurementEditorView(original: nil)
        }
        .onAppear { store.reload() }
        .deleteMeasurementDialog(record: $recordToDelete) { store.delete(id: $0.id) }
        .bodyStoreAlert(store)
    }
}

/// One record in a list: date and time, a few values, and its body fat if it has one.
struct MeasurementRow: View {
    var record: MeasurementValues
    var estimate: BodyFatEstimate?

    @Environment(\.locale) private var locale
    @Environment(\.unitSystem) private var units

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.takenAt, format: .dateTime.weekday(.abbreviated).day().month().year().hour().minute())
                    .font(.headline)
                Text(verbatim: BodyText.summary(record, units, locale: locale))
                    .font(.subheadline)
                    .foregroundStyle(.secondaryText)
                    .lineLimit(2)
            }
            Spacer()
            if case .percent(let percent) = estimate?.result {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: UnitText.bodyFat(percent, locale: locale))
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                    Text("estimate")
                        .font(.caption)
                        .foregroundStyle(.secondaryText)
                }
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// FR-BM-4: deleting a record asks first.
    func deleteMeasurementDialog(
        record: Binding<MeasurementValues?>,
        delete: @escaping (MeasurementValues) -> Void
    ) -> some View {
        confirmationDialog(
            "Delete this measurement?",
            isPresented: Binding(get: { record.wrappedValue != nil }, set: { if !$0 { record.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: record.wrappedValue
        ) { value in
            Button("Delete measurement", role: .destructive) { delete(value) }
        } message: { _ in
            Text("All values in this record are deleted. This cannot be undone.")
        }
    }

    func bodyStoreAlert(_ store: BodyStore) -> some View {
        alert("Something went wrong", isPresented: Binding(
            get: { store.message != nil }, set: { if !$0 { store.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let message = store.message { Text(message) }
        }
    }
}

#Preview {
    NavigationStack { BodySectionView() }
        .environment(BodyStore.preview)
        .appliesAppSettings()
        .environment(AppSettings.preview)
}
