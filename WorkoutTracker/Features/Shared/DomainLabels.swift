import Foundation

// Localized names for the Domain enums. The Domain layer stores plain
// identifiers; only screens turn them into text (NFR-6). The strings
// themselves live in Localizable.xcstrings, in English and Turkish.

extension ExerciseType {
    var label: LocalizedStringResource {
        switch self {
        case .freeWeight: "Free weight"
        case .bodyweight: "Bodyweight"
        case .cardio: "Cardio"
        }
    }
}

extension Equipment {
    var label: LocalizedStringResource {
        switch self {
        case .barbell: "Barbell"
        case .dumbbell: "Dumbbell"
        case .kettlebell: "Kettlebell"
        case .machine: "Machine"
        case .cable: "Cable"
        case .band: "Band"
        case .bodyweight: "Bodyweight"
        case .other: "Other"
        }
    }
}

extension CardioActivity {
    var label: LocalizedStringResource {
        switch self {
        case .running: "Running"
        case .cycling: "Cycling"
        case .walking: "Walking"
        case .swimming: "Swimming"
        }
    }
}

extension MuscleRegion {
    var label: LocalizedStringResource {
        switch self {
        case .chest: "Chest"
        case .frontDelts: "Front delts"
        case .biceps: "Biceps"
        case .forearms: "Forearms"
        case .abs: "Abs"
        case .obliques: "Obliques"
        case .quads: "Quads"
        case .adductors: "Adductors"
        case .calves: "Calves"
        case .traps: "Traps"
        case .rearDelts: "Rear delts"
        case .triceps: "Triceps"
        case .lats: "Lats"
        case .midBack: "Mid back"
        case .lowerBack: "Lower back"
        case .glutes: "Glutes"
        case .hamstrings: "Hamstrings"
        }
    }
}

extension ExerciseSummary {
    /// Built-in names are stored in English and translated in Localizable.xcstrings,
    /// keyed by the English name. Custom names are shown exactly as the user typed them.
    /// The English name stays searchable, since many gym-goers know it.
    func localized(bundle: Bundle = .main) -> ExerciseSummary {
        guard isBuiltIn else { return self }
        let translated = bundle.localizedString(forKey: name, value: name, table: nil)
        guard translated != name else { return self }
        var copy = self
        copy.alternateNames.append(name)
        copy.name = translated
        return copy
    }
}
