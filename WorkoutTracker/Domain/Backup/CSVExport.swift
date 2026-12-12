import Foundation

// Domain layer: pure Swift (no SwiftUI or SwiftData imports).

/// CSV files for spreadsheets (FR-SE-5), built from a `BackupFile`.
///
/// - Comma separated, one header row, CRLF line ends (RFC 4180).
/// - Values are metric, with the unit in the column name (FR-SE-1).
/// - Numbers use a dot as the decimal mark whatever the language, so they
///   import the same everywhere. Dates are ISO 8601 in UTC.
/// - The file starts with a UTF-8 byte order mark, so Excel shows Turkish
///   letters in exercise names correctly.
nonisolated enum CSVExport {
    static let sessionHeader = [
        "session_id", "session_start", "session_end",
        "exercise", "exercise_type", "exercise_order", "set_number",
        "reps", "weight_kg",
        "duration_s", "distance_km", "pace_s_per_km", "elevation_gain_m",
    ]

    static let measurementHeader = [
        "measurement_id", "taken_at", "weight_kg", "height_cm",
        "neck_cm", "shoulders_cm", "chest_cm", "waist_cm", "hips_cm",
        "left_arm_cm", "right_arm_cm", "left_forearm_cm", "right_forearm_cm",
        "left_thigh_cm", "right_thigh_cm", "left_calf_cm", "right_calf_cm",
    ]

    /// One row per weight set and one per cardio entry, oldest session first.
    static func sessions(_ backup: BackupFile) -> Data {
        let exercises = Dictionary(uniqueKeysWithValues: backup.exercises.map { ($0.id, $0) })
        let entriesBySession = Dictionary(grouping: backup.entries) { $0.sessionID }
        let setsByEntry = Dictionary(grouping: backup.sets) { $0.entryID }

        var rows = [sessionHeader]
        for session in backup.sessions.sorted(by: { $0.startedAt < $1.startedAt }) {
            let sessionColumns = [session.id.uuidString, BackupDate.string(from: session.startedAt), date(session.endedAt)]
            let entries = (entriesBySession[session.id] ?? []).sorted { $0.sortIndex < $1.sortIndex }
            for (entryNumber, entry) in entries.enumerated() {
                let exercise = entry.exerciseID.flatMap { exercises[$0] }
                let exerciseColumns = [exercise?.name ?? "", exercise?.type ?? "", String(entryNumber + 1)]
                let sets = (setsByEntry[entry.id] ?? []).sorted { $0.sortIndex < $1.sortIndex }
                if sets.isEmpty {
                    // A cardio entry, or a weight entry with no sets yet.
                    rows.append(sessionColumns + exerciseColumns + [
                        "", "", "",
                        number(entry.durationSeconds), number(entry.distanceKm),
                        number(entry.paceSecondsPerKm), number(entry.elevationGainM),
                    ])
                }
                for (setNumber, set) in sets.enumerated() {
                    rows.append(sessionColumns + exerciseColumns + [
                        String(setNumber + 1), String(set.reps), number(set.weightKg),
                        "", "", "", "",
                    ])
                }
            }
        }
        return file(rows)
    }

    /// One row per measurement, oldest first.
    static func measurements(_ backup: BackupFile) -> Data {
        var rows = [measurementHeader]
        for m in backup.measurements.sorted(by: { $0.takenAt < $1.takenAt }) {
            rows.append([m.id.uuidString, BackupDate.string(from: m.takenAt)] + [
                m.weightKg, m.heightCm, m.neckCm, m.shouldersCm, m.chestCm, m.waistCm, m.hipsCm,
                m.leftArmCm, m.rightArmCm, m.leftForearmCm, m.rightForearmCm,
                m.leftThighCm, m.rightThighCm, m.leftCalfCm, m.rightCalfCm,
            ].map(number))
        }
        return file(rows)
    }

    // MARK: Formatting

    /// Quotes a field only when it holds a comma, quote or line break.
    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// `60` for whole numbers, `77.5` otherwise; empty when there is no value.
    /// Rounded to 3 decimals: whole milliseconds for a stopwatch duration
    /// (`2281.7751619815826` → `2281.775`), and more than any weight or tape
    /// measurement needs. Only the CSV is rounded; the JSON backup keeps every digit.
    static func number(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "" }
        let rounded = (value * 1000).rounded() / 1000
        if rounded == rounded.rounded(), abs(rounded) < 1e15 {
            return String(Int64(rounded))
        }
        return String(rounded)
    }

    private static func date(_ value: Date?) -> String {
        value.map(BackupDate.string(from:)) ?? ""
    }

    private static func file(_ rows: [[String]]) -> Data {
        let text = rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
        return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
    }
}
