import SwiftUI

/// Records a new measurement or edits one (FR-BM-1, FR-BM-2, FR-BM-4). Every
/// value is optional; values are typed in the user's units and stored in metric
/// (FR-SE-1). Left and right limbs have their own fields (D-2).
struct MeasurementEditorView: View {
    /// The record to edit, or nil for a new one.
    var original: MeasurementValues?

    @Environment(BodyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.unitSystem) private var units

    @State private var takenAt = Date.now
    @State private var texts: [MeasurementField: String] = [:]
    @State private var feet = ""
    @State private var inches = ""
    /// The texts as first filled in. A field still showing them keeps the
    /// stored, unrounded value (section 6.5).
    @State private var shown: [MeasurementField: String] = [:]
    @State private var shownFeet = ""
    @State private var shownInches = ""
    @State private var problems: [MeasurementInput.Problem] = []
    @State private var hasLoaded = false
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date and time", selection: $takenAt, in: ...Date.now)
                        .frame(minHeight: 44)
                } footer: {
                    Text("Fill in only what you measured. Each record keeps its own date and time.")
                        .foregroundStyle(.secondaryText)
                }

                Section(titled: "General") {
                    row(.weight)
                    heightRow
                }

                Section(titled: "Torso") {
                    ForEach(MeasurementField.torso, id: \.self) { row($0) }
                }

                Section {
                    ForEach(MeasurementLimb.allCases, id: \.self) { limb in
                        LabeledContent {
                            HStack(spacing: 4) {
                                field(limb.left)
                                field(limb.right)
                                lengthSymbol
                            }
                        } label: {
                            Text(limb.label)
                        }
                    }
                } header: {
                    HStack {
                        SectionHeader("Limbs")
                        Spacer()
                        Text("Left · Right").foregroundStyle(.secondaryText)
                    }
                }

                if !problems.isEmpty {
                    Section {
                        ForEach(problems, id: \.self) { problem in
                            Label { Text(text(for: problem)) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                                .foregroundStyle(.danger)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(original == nil ? "New measurement" : "Edit measurement")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
                #if os(iOS)
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isTyping = false }
                }
                #endif
            }
            .onAppear(perform: load)
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 600)
        #endif
    }

    // MARK: Rows

    private func row(_ field: MeasurementField) -> some View {
        LabeledContent {
            HStack(spacing: 4) {
                self.field(field)
                Text(verbatim: symbol(for: field))
                    .foregroundStyle(.secondaryText)
                    .frame(minWidth: 24, alignment: .leading)
            }
        } label: {
            Text(field.label)
        }
    }

    @ViewBuilder
    private var heightRow: some View {
        switch units {
        case .metric:
            row(.height)
        case .imperial:
            LabeledContent {
                HStack(spacing: 4) {
                    GymNumberField(title: "Feet", text: $feet, keypad: .whole, width: 56)
                        .focused($isTyping)
                    Text("ft").foregroundStyle(.secondaryText)
                    GymNumberField(title: "Inches", text: $inches, keypad: .decimal, width: 72)
                        .focused($isTyping)
                    Text("in").foregroundStyle(.secondaryText)
                }
            } label: {
                Text(MeasurementField.height.label)
            }
        }
    }

    /// The field's spoken name is the full one, e.g. "Left calf" (NFR-9).
    private func field(_ field: MeasurementField) -> some View {
        GymNumberField(
            title: "Value",
            text: Binding(get: { texts[field] ?? "" }, set: { texts[field] = $0 }),
            keypad: .decimal
        )
        .focused($isTyping)
        .accessibilityLabel(Text(field.label))
    }

    private var lengthSymbol: some View {
        Text(verbatim: UnitText.lengthSymbol(DisplayUnits.lengthUnit(units), locale: locale))
            .foregroundStyle(.secondaryText)
            .frame(minWidth: 24, alignment: .leading)
    }

    private func symbol(for field: MeasurementField) -> String {
        switch field.kind {
        case .weight: UnitText.weightSymbol(units, locale: locale)
        case .height, .circumference: UnitText.lengthSymbol(DisplayUnits.lengthUnit(units), locale: locale)
        }
    }

    // MARK: Loading and saving

    private func load() {
        guard !hasLoaded else { return }
        hasLoaded = true
        guard let original else { return }
        takenAt = original.takenAt
        for field in original.filledFields {
            guard let value = original[field] else { continue }
            texts[field] = UnitText.tenths(MeasurementUnits.display(value, field, units), locale: locale)
        }
        if units == .imperial, let cm = original.heightCm {
            let parts = FeetAndInches(centimetres: cm)
            feet = "\(parts.feet)"
            inches = UnitText.tenths(parts.inches, locale: locale)
        }
        shown = texts
        shownFeet = feet
        shownInches = inches
    }

    private func save() {
        isTyping = false
        var unchanged = Set(MeasurementField.allCases.filter { field in
            field != .height && (texts[field] ?? "") == (shown[field] ?? "")
        })
        let heightUnchanged = units == .imperial
            ? feet == shownFeet && inches == shownInches
            : (texts[.height] ?? "") == (shown[.height] ?? "")
        if heightUnchanged { unchanged.insert(.height) }
        if original == nil { unchanged = [] }

        let now = Date.now
        let result = MeasurementInput.values(
            base: original ?? MeasurementValues(takenAt: takenAt),
            takenAt: takenAt,
            texts: texts,
            feet: feet,
            inches: inches,
            unchanged: unchanged,
            system: units,
            now: now
        )
        problems = result.problems
        guard problems.isEmpty else { return }
        if store.save(result.values, now: now) { dismiss() }
    }

    private func text(for problem: MeasurementInput.Problem) -> LocalizedStringResource {
        switch problem {
        case .empty:
            return "Fill in at least one value."
        case .futureDate:
            return "The date and time can't be in the future."
        case .notNumber(let field):
            let name = String(localized: field.label, in: locale)
            if field == .height && units == .imperial {
                return "Height: feet must be a whole number, inches a number below 12."
            }
            return "\(name) must be a number."
        case .outOfRange(let field):
            let name = String(localized: field.label, in: locale)
            let range = MeasurementRules.range(for: field)
            let low = UnitText.measurement(range.lowerBound, field, units, locale: locale)
            let high = UnitText.measurement(range.upperBound, field, units, locale: locale)
            return "\(name) must be between \(low) and \(high)."
        }
    }
}

#Preview {
    MeasurementEditorView(original: nil)
        .environment(BodyStore.preview)
        .appliesAppSettings()
        .environment(AppSettings.preview)
}
