// Domain layer: pure Swift (no SwiftUI or SwiftData imports).
// These enums are the shared vocabulary from the spec's glossary. Storage
// saves their `rawValue` strings; screens turn them into localized labels.

/// Weight exercises are free weight or bodyweight; everything else is cardio (glossary).
nonisolated enum ExerciseType: String, CaseIterable, Codable, Sendable {
    case freeWeight
    case bodyweight
    case cardio

    var isWeight: Bool { self != .cardio }
}

/// Cardio activities in v1 (FR-CA-1).
nonisolated enum CardioActivity: String, CaseIterable, Codable, Sendable {
    case running
    case cycling
    case walking
    case swimming
}

/// Equipment used by an exercise, for library filtering (FR-EX-3, FR-EX-4).
nonisolated enum Equipment: String, CaseIterable, Codable, Sendable {
    case barbell
    case dumbbell
    case kettlebell
    case machine
    case cable
    case band
    case bodyweight
    case other
}

/// Whether a muscle is a primary or secondary target of an exercise.
nonisolated enum MuscleRole: String, CaseIterable, Codable, Sendable {
    case primary
    case secondary
}

/// Which side of the body map a region is drawn on.
nonisolated enum BodyView: String, CaseIterable, Codable, Sendable {
    case front
    case back
}

/// Body-map muscle regions (D-3). Calves appear on both views.
nonisolated enum MuscleRegion: String, CaseIterable, Codable, Sendable {
    // Front
    case chest, frontDelts, biceps, forearms, abs, obliques, quads, adductors
    // Both
    case calves
    // Back
    case traps, rearDelts, triceps, lats, midBack, lowerBack, glutes, hamstrings

    var views: Set<BodyView> {
        switch self {
        case .calves:
            return [.front, .back]
        case .chest, .frontDelts, .biceps, .forearms, .abs, .obliques, .quads, .adductors:
            return [.front]
        case .traps, .rearDelts, .triceps, .lats, .midBack, .lowerBack, .glutes, .hamstrings:
            return [.back]
        }
    }
}

/// Sex from the profile; selects the body map and body-fat formula (FR-EX-1, section 6.4).
nonisolated enum Sex: String, CaseIterable, Codable, Sendable {
    case male
    case female
}
