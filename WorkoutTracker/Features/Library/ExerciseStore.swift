import Foundation
import Observation

/// The exercise library as screens see it: plain `ExerciseSummary` values, loaded
/// through the repository protocol (NFR-8). One store is shared by the Library tab
/// and every exercise picker, so a change in one shows up in the other.
@Observable
final class ExerciseStore {
    /// Every exercise, hidden ones included; lists filter them out by default.
    private(set) var exercises: [ExerciseSummary] = []
    /// FR-EX-8: most recently logged exercises, newest first.
    private(set) var recentIDs: [UUID] = []

    @ObservationIgnored private let repository: any ExerciseRepository
    /// The app's language, for built-in exercise names (FR-SE-2).
    @ObservationIgnored private var locale: Locale

    init(repository: any ExerciseRepository, locale: Locale) {
        self.repository = repository
        self.locale = locale
        reload()
    }

    /// The language changed in Settings: translate the built-in names again.
    func setLocale(_ newLocale: Locale) {
        guard newLocale != locale else { return }
        locale = newLocale
        reload()
    }

    /// Reads everything again, e.g. when a list appears after a session was logged.
    func reload() {
        do {
            exercises = try repository.summaries(includeHidden: true).map { $0.localized(in: locale) }
            recentIDs = try repository.recentExerciseIDs(limit: ExerciseLibrary.recentLimit)
        } catch {
            // Reading an on-device store only fails if the database is broken;
            // keep showing the last good data rather than an empty screen.
            assertionFailure("Loading exercises failed: \(error)")
        }
    }

    func exercise(id: UUID) -> ExerciseSummary? {
        exercises.first { $0.id == id }
    }

    func content(for query: ExerciseQuery) -> ExerciseListContent {
        ExerciseLibrary.content(exercises, query: query, recentIDs: recentIDs)
    }

    /// Names of all other exercises, in every language shown, for the duplicate-name check.
    func otherNames(excluding id: UUID?) -> [String] {
        exercises.filter { $0.id != id }.flatMap { [$0.name] + $0.alternateNames }
    }

    @discardableResult
    func create(_ draft: ExerciseDraft) throws -> UUID {
        defer { reload() }
        return try repository.create(draft)
    }

    func update(id: UUID, with draft: ExerciseDraft) throws {
        defer { reload() }
        try repository.update(id: id, with: draft)
    }

    /// Returns true if deleted, false if it had to be hidden instead (FR-EX-6).
    @discardableResult
    func delete(id: UUID) throws -> Bool {
        defer { reload() }
        return try repository.delete(id: id)
    }

    func setHidden(id: UUID, _ hidden: Bool) throws {
        defer { reload() }
        try repository.setHidden(id: id, hidden)
    }
}

extension ExerciseStore {
    /// A store over in-memory sample data, for previews.
    static var preview: ExerciseStore { ExerciseStore(repository: PreviewData.exerciseRepository, locale: Locale(identifier: "en")) }
}
