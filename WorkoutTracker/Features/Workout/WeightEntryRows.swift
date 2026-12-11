import SwiftUI

/// A weight entry's sets and the row that adds the next one (FR-WL-5, FR-WL-6, FR-WL-8).
struct WeightEntryRows: View {
    var editor: SessionEditor
    var entry: EntryDetail
    /// Reps and metric weight of a set that passed the input checks.
    var onAddSet: (Int, Double) -> Void

    @Environment(\.unitSystem) private var units
    @State private var repsText = ""
    @State private var weightText = ""
    @State private var problem: SetInput.Problem?
    @State private var editingSet: SetDetail?

    private var isBodyweight: Bool { entry.exerciseType == .bodyweight }

    var body: some View {
        if let last = editor.lastSessionSets[entry.exerciseID], !last.isEmpty {
            // NFR-5: last session's values for the same exercise.
            Text("Last time: \(last.map { lastSetText($0) }.formatted(.list(type: .and, width: .narrow)))")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }

        ForEach(Array(entry.sets.enumerated()), id: \.element.id) { index, set in
            Button {
                editingSet = set
            } label: {
                SetRow(
                    number: index + 1,
                    text: UnitText.set(reps: set.reps, load: editor.load(of: set, in: entry), units),
                    isPR: editor.prSetIDs.contains(set.id)
                )
            }
            .buttonStyle(.plain)
            .swipeActions {
                Button("Delete", systemImage: "trash", role: .destructive) { editor.deleteSet(id: set.id) }
            }
            .contextMenu {
                Button("Edit", systemImage: "pencil") { editingSet = set }
                Button("Delete", systemImage: "trash", role: .destructive) { editor.deleteSet(id: set.id) }
            }
        }

        addRow
            .sheet(item: $editingSet) { set in
                SetEditorSheet(
                    set: set,
                    isBodyweight: isBodyweight,
                    onSave: { reps, kg in editor.updateSet(id: set.id, reps: reps, weightKg: kg) },
                    onDelete: { editor.deleteSet(id: set.id) }
                )
            }
    }

    private var hint: SetValues? { editor.nextSetHint(for: entry) }

    private var addRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                Text(verbatim: "\(entry.sets.count + 1)")
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 24, alignment: .leading)
                    .frame(minHeight: 44)
                captioned(Text("Reps")) {
                    GymNumberField(title: "Reps", text: $repsText, prompt: hint.map { "\($0.reps)" }, keypad: .whole, width: 60)
                }
                Text(verbatim: "×")
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                if isBodyweight {
                    Text("BW +")
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .frame(minHeight: 44)
                }
                captioned(Text(verbatim: UnitText.weightSymbol(units))) {
                    GymNumberField(
                        title: "Weight",
                        text: $weightText,
                        prompt: hint.map { displayNumber(kg: $0.weightKg) } ?? (isBodyweight ? "0" : nil),
                        keypad: .decimal,
                        width: 76
                    )
                }
                Spacer(minLength: 0)
                Button(action: add) {
                    Label("Add set", systemImage: "plus.circle.fill")
                        .labelStyle(.iconOnly)
                        .font(.largeTitle)
                        .gymTapTarget()
                }
                .buttonStyle(.borderless)
            }
            if let problem {
                Text(problem.message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .onSubmit(add)
    }

    /// A field with its name in small text underneath, so the field itself stays short.
    private func captioned(_ caption: Text, @ViewBuilder field: () -> some View) -> some View {
        VStack(spacing: 2) {
            field()
            caption
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func add() {
        let displayHint = hint.map {
            SetValues(reps: $0.reps, weightKg: DisplayUnits.displayWeight(kg: $0.weightKg, units))
        }
        switch SetInput.parse(repsText: repsText, weightText: weightText, hint: displayHint, isBodyweight: isBodyweight) {
        case .success(let parsed):
            problem = nil
            onAddSet(parsed.reps, DisplayUnits.kilograms(fromDisplay: parsed.weight, units))
            repsText = ""
            weightText = ""
        case .failure(let failure):
            problem = failure
        }
    }

    private func displayNumber(kg: Double) -> String {
        UnitText.number(UnitConversion.roundedToTenth(DisplayUnits.displayWeight(kg: kg, units)))
    }

    private func lastSetText(_ values: SetValues) -> String {
        let load = SetLoad.describe(exerciseType: isBodyweight ? .bodyweight : .freeWeight,
                                    loggedWeightKg: values.weightKg, bodyWeightKg: nil)
        return UnitText.set(reps: values.reps, load: load, units)
    }
}

/// One logged set: number, "8 × 60 kg", and the PR marker.
struct SetRow: View {
    var number: Int
    var text: String
    var isPR: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: "\(number)")
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .leading)
            Text(verbatim: text)
                .font(.body.monospacedDigit())
            Spacer()
            if isPR {
                // FR-WL-8: a compact trophy, so the set text keeps the room; VoiceOver reads "New PR".
                Label("New PR", systemImage: "trophy.fill")
                    .labelStyle(.iconOnly)
                    .font(.body.bold())
                    .foregroundStyle(.orange)
                    .padding(8)
                    .background(.orange.opacity(0.15), in: .circle)
                    .help(Text("New PR"))
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// Edits or deletes one set. Saving checks the same rules as adding (FR-WL-5).
struct SetEditorSheet: View {
    var set: SetDetail
    var isBodyweight: Bool
    /// Returns false when storage refused the change; the sheet then stays open.
    var onSave: (Int, Double) -> Bool
    var onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.unitSystem) private var units
    @State private var repsText = ""
    @State private var weightText = ""
    @State private var problem: SetInput.Problem?

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("Reps") {
                    GymNumberField(title: "Reps", text: $repsText, keypad: .whole)
                }
                LabeledContent {
                    GymNumberField(title: "Weight", text: $weightText, keypad: .decimal, width: 96)
                } label: {
                    if isBodyweight {
                        Text("Added weight (\(UnitText.weightSymbol(units)))")
                    } else {
                        Text("Weight (\(UnitText.weightSymbol(units)))")
                    }
                }
                if let problem {
                    Text(problem.message).foregroundStyle(.red)
                }
                Section {
                    Button("Delete set", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                    .frame(minHeight: 44)
                }
            }
            .navigationTitle("Edit set")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
            .onAppear {
                repsText = "\(set.reps)"
                weightText = UnitText.number(DisplayUnits.displayWeight(kg: set.weightKg, units), fractionDigits: 3)
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 260)
        #endif
    }

    private func save() {
        switch SetInput.parse(repsText: repsText, weightText: weightText, hint: nil, isBodyweight: isBodyweight) {
        case .success(let parsed):
            if onSave(parsed.reps, DisplayUnits.kilograms(fromDisplay: parsed.weight, units)) { dismiss() }
        case .failure(let failure):
            problem = failure
        }
    }
}

extension SetInput.Problem {
    var message: LocalizedStringResource {
        switch self {
        case .repsMissing: "Enter the reps."
        case .repsNotWholeNumber: "Reps must be a whole number."
        case .repsBelowOne: "Reps must be 1 or more."
        case .weightMissing: "Enter the weight."
        case .weightNotNumber: "The weight must be a number."
        case .weightNegative: "The weight must be 0 or more."
        }
    }
}
