import Foundation

// Domain layer: pure Swift (no SwiftUI or SwiftData imports).

/// Turns a `BackupFile` into JSON bytes and back (FR-SE-5, FR-SE-6).
nonisolated enum BackupCoding {
    static func encode(_ backup: BackupFile) throws -> Data {
        let encoder = JSONEncoder()
        // Sorted keys and indentation: readable, and the same data always gives the same bytes.
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(BackupDate.string(from: date))
        }
        return try encoder.encode(backup)
    }

    /// Reads a backup and checks it can be imported. Throws `BackupError`.
    static func decode(_ data: Data) throws -> BackupFile {
        // Read the header first, so a newer or foreign file gets a clear reason.
        struct Header: Decodable {
            var app: String?
            var formatVersion: Int?
        }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else {
            throw BackupError.unreadable
        }
        guard header.app == BackupFile.appIdentifier, let version = header.formatVersion else {
            throw BackupError.notABackup
        }
        guard version <= BackupFile.currentFormatVersion else {
            throw BackupError.newerVersion(version)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = BackupDate.date(from: text) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Not an ISO 8601 date: \(text)"
                )
            }
            return date
        }
        let backup: BackupFile
        do {
            backup = try decoder.decode(BackupFile.self, from: data)
        } catch {
            throw BackupError.unreadable
        }
        try backup.validate()
        return backup
    }
}

/// ISO 8601 in UTC with milliseconds, e.g. `2027-01-15T08:00:00.250Z` (spec section 5).
///
/// Times are kept to the millisecond. A date that already falls on a whole
/// millisecond (every time the app shows or a person types) comes back exactly.
nonisolated enum BackupDate {
    private static let wholeSeconds = Date.ISO8601FormatStyle(timeZone: .gmt)

    static func string(from date: Date) -> String {
        let totalMilliseconds = (date.timeIntervalSinceReferenceDate * 1000).rounded()
        let seconds = (totalMilliseconds / 1000).rounded(.down)
        let milliseconds = Int(totalMilliseconds - seconds * 1000)
        let base = Date(timeIntervalSinceReferenceDate: seconds).formatted(wholeSeconds) // …T08:00:00Z
        let fraction = String(format: ".%03d", milliseconds)
        return String(base.dropLast()) + fraction + "Z"
    }

    /// Accepts dates with or without a fraction of a second.
    static func date(from text: String) -> Date? {
        guard text.hasSuffix("Z") else { return nil }
        var body = text.dropLast()
        var milliseconds = 0.0
        if let dot = body.lastIndex(of: ".") {
            let digits = body[body.index(after: dot)...]
            guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
                  let value = Double("0." + digits)
            else { return nil }
            milliseconds = (value * 1000).rounded()
            body = body[..<dot]
        }
        guard let whole = try? wholeSeconds.parse(String(body) + "Z") else { return nil }
        // Built from whole seconds plus whole milliseconds, so the result is exact.
        return Date(timeIntervalSinceReferenceDate: whole.timeIntervalSinceReferenceDate + milliseconds / 1000)
    }
}

/// The backup reminder (FR-SE-7).
nonisolated enum BackupReminder {
    /// A reminder shows once the last backup is more than this old.
    static let maxAge: TimeInterval = 14 * 24 * 60 * 60

    /// True if there has never been a backup, or the last one is more than 14 days old.
    static func isDue(lastBackup: Date?, now: Date) -> Bool {
        guard let lastBackup else { return true }
        return now.timeIntervalSince(lastBackup) > maxAge
    }
}
