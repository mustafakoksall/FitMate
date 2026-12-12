import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// Library rules (FR-EX-4 to FR-EX-8): pure Domain functions first, then the repository.
@MainActor
struct ExerciseLibraryTests {
    private func summary(
        _ name: String, _ type: ExerciseType = .freeWeight, _ equipment: Equipment = .barbell,
        primary: [MuscleRegion] = [.chest], hidden: Bool = false
    ) -> ExerciseSummary {
        ExerciseSummary(
            id: UUID(), name: name, type: type, equipment: equipment,
            cardioActivity: type == .cardio ? .running : nil,
            primaryMuscles: type == .cardio ? [] : primary, secondaryMuscles: [],
            isBuiltIn: false, isHidden: hidden, isUsed: false
        )
    }

    // MARK: Domain

    @Test func searchIgnoresCaseAndFiltersCombine() {
        let bench = summary("Barbell Bench Press")
        let fly = summary("Dumbbell Fly", .freeWeight, .dumbbell)
        let squat = summary("Barbell Squat", primary: [.quads])
        let all = [bench, fly, squat]

        var query = ExerciseQuery(searchText: "  bench ")
        #expect(ExerciseLibrary.content(all, query: query, recentIDs: []).all == [bench])

        query = ExerciseQuery(equipment: .barbell, muscle: .chest)
        #expect(ExerciseLibrary.content(all, query: query, recentIDs: []).all == [bench])
    }

    @Test func cardioOnlyShowsUnderCardioFilterNeverUnderMuscle() {
        let run = summary("Running", .cardio, .other)
        let bench = summary("Bench Press")
        let all = [run, bench]

        #expect(ExerciseLibrary.content(all, query: ExerciseQuery(type: .cardio), recentIDs: []).all == [run])
        for muscle in MuscleRegion.allCases {
            let shown = ExerciseLibrary.content(all, query: ExerciseQuery(muscle: muscle), recentIDs: []).all
            #expect(!shown.contains(run))
        }
    }

    @Test func hiddenExercisesOnlyWhenAsked() {
        let hidden = summary("Old Press", hidden: true)
        let visible = summary("Bench Press")
        #expect(ExerciseLibrary.content([hidden, visible], query: ExerciseQuery(), recentIDs: []).all == [visible])
        let withHidden = ExerciseLibrary.content([hidden, visible], query: ExerciseQuery(includeHidden: true), recentIDs: [])
        #expect(withHidden.all == [visible, hidden])
    }

    @Test func recentIsNewestFirstUniqueAndCappedAtTen() {
        let ids = (0..<12).map { _ in UUID() }
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        var logs = ids.enumerated().map { (exerciseID: $1, date: base.addingTimeInterval(Double($0) * 60)) }
        // Logging the first exercise again makes it the newest.
        logs.append((exerciseID: ids[0], date: base.addingTimeInterval(10_000)))

        let recent = ExerciseLibrary.recentExerciseIDs(from: logs)
        #expect(recent.count == 10)
        #expect(recent.first == ids[0])
        #expect(recent[1] == ids[11])
        #expect(Set(recent).count == 10)
    }

    @Test func recentGroupFollowsFilters() {
        let run = summary("Running", .cardio, .other)
        let bench = summary("Bench Press")
        let content = ExerciseLibrary.content([run, bench], query: ExerciseQuery(type: .cardio), recentIDs: [bench.id, run.id])
        #expect(content.recent == [run])
    }

    @Test func draftValidation() {
        var draft = ExerciseDraft()
        #expect(draft.problems(otherNames: []) == [.emptyName, .noPrimaryMuscle])

        draft.name = "bench press "
        draft.primaryMuscles = [.chest]
        #expect(draft.problems(otherNames: ["Bench Press"]) == [.duplicateName])
        #expect(draft.problems(otherNames: []).isEmpty)

        draft.type = .cardio
        #expect(draft.problems(otherNames: []) == [.noCardioActivity])
        draft.cardioActivity = .cycling
        let saved = draft.normalized
        #expect(saved.primaryMuscles.isEmpty) // FR-EX-7
        #expect(saved.name == "bench press")
    }

    // MARK: Repository

    private func makeRepositories() throws -> (SwiftDataExerciseRepository, SwiftDataSessionRepository) {
        let context = ModelContext(try ModelContainerFactory.make(inMemory: true))
        return (SwiftDataExerciseRepository(context: context), SwiftDataSessionRepository(context: context))
    }

    private func draft(_ name: String) -> ExerciseDraft {
        var draft = ExerciseDraft()
        draft.name = name
        draft.primaryMuscles = [.chest]
        draft.secondaryMuscles = [.triceps, .chest]
        return draft
    }

    @Test func createEditAndDeleteCustomExercise() throws {
        let (exercises, _) = try makeRepositories()
        let id = try exercises.create(draft("Floor Press"))

        var created = try #require(try exercises.summaries(includeHidden: true).first { $0.id == id })
        #expect(created.primaryMuscles == [.chest])
        #expect(created.secondaryMuscles == [.triceps]) // primary wins over secondary
        #expect(created.canDelete)

        var edit = ExerciseDraft(created)
        edit.name = "Dumbbell Floor Press"
        edit.equipment = .dumbbell
        try exercises.update(id: id, with: edit)
        created = try #require(try exercises.summaries(includeHidden: true).first { $0.id == id })
        #expect(created.name == "Dumbbell Floor Press")
        #expect(created.equipment == .dumbbell)

        #expect(throws: RepositoryError.invalidExercise) { try exercises.create(self.draft("dumbbell floor press")) }
        #expect(try exercises.delete(id: id))
        #expect(try exercises.summaries(includeHidden: true).isEmpty)
    }

    @Test func usedExerciseIsHiddenAndKeepsItsType() throws {
        let (exercises, sessions) = try makeRepositories()
        let id = try exercises.create(draft("Floor Press"))
        let exercise = try #require(try exercises.all(includeHidden: true).first)
        let session = try sessions.create(startedAt: .now, endedAt: nil)
        try sessions.addEntry(to: session, exercise: exercise)

        let summary = try #require(try exercises.summaries(includeHidden: true).first)
        #expect(summary.isUsed)
        #expect(!summary.canDelete)

        var cardio = ExerciseDraft(summary)
        cardio.type = .cardio
        cardio.cardioActivity = .running
        #expect(throws: RepositoryError.exerciseInUse) { try exercises.update(id: id, with: cardio) }

        #expect(try exercises.delete(id: id) == false) // FR-EX-6: hidden instead
        #expect(try exercises.summaries(includeHidden: true).first?.isHidden == true)
        try exercises.setHidden(id: id, false)
        #expect(try exercises.summaries(includeHidden: false).count == 1)
    }

    @Test func builtInExerciseCannotBeEdited() throws {
        let (exercises, _) = try makeRepositories()
        let builtIn = try exercises.create(name: "Bench Press", type: .freeWeight, equipment: .barbell,
                                           cardioActivity: nil, muscles: [])
        builtIn.isBuiltIn = true
        #expect(throws: RepositoryError.builtInExercise) {
            try exercises.update(id: builtIn.id, with: self.draft("Renamed"))
        }
    }

    @Test func recentComesFromSessionDates() throws {
        let (exercises, sessions) = try makeRepositories()
        try exercises.create(draft("A"))
        try exercises.create(draft("B"))
        let rows = try exercises.all(includeHidden: false)
        let a = try #require(rows.first { $0.name == "A" })
        let b = try #require(rows.first { $0.name == "B" })

        let older = try sessions.create(startedAt: Date(timeIntervalSince1970: 1_000), endedAt: nil)
        try sessions.addEntry(to: older, exercise: a)
        let newer = try sessions.create(startedAt: Date(timeIntervalSince1970: 2_000), endedAt: nil)
        try sessions.addEntry(to: newer, exercise: b)

        #expect(try exercises.recentExerciseIDs(limit: 10) == [b.id, a.id])
    }

    // MARK: Localisation (NFR-6)

    @Test func turkishStringsAreBundled() throws {
        let path = try #require(Bundle.main.path(forResource: "Localizable", ofType: "strings",
                                                 inDirectory: nil, forLocalization: "tr"))
        let table = try #require(NSDictionary(contentsOfFile: path) as? [String: String])
        #expect(table["Library"] == "Kütüphane")
        for section in AppSection.allCases {
            #expect(table[section.title.key] != nil, "Missing Turkish for \(section.title.key)")
        }
    }

    /// Every built-in exercise in exercises.json has a Turkish name.
    @Test func everyBuiltInExerciseHasATurkishName() throws {
        let table = try turkishTable()
        for exercise in try ExerciseCatalog.load() {
            let turkish = try #require(table[exercise.name], "No Turkish name for \(exercise.name)")
            #expect(turkish != exercise.name, "Turkish name for \(exercise.name) is untranslated")
        }
    }

    @Test func builtInNamesAreTranslatedAndEnglishStaysSearchable() throws {
        let turkish = Locale(identifier: "tr")

        var pushUp = summary("Push Up", .bodyweight, .bodyweight)
        pushUp.isBuiltIn = true
        let shown = pushUp.localized(in: turkish)
        #expect(shown.name == "Şınav")
        #expect(shown.alternateNames == ["Push Up"])

        // Custom names are shown exactly as typed, even if a translation exists.
        let custom = summary("Push Up", .bodyweight, .bodyweight).localized(in: turkish)
        #expect(custom.name == "Push Up")

        // English is shown in English, whatever the device's language is (FR-SE-2).
        #expect(pushUp.localized(in: Locale(identifier: "en")).name == "Push Up")

        for search in ["şınav", "push"] {
            let found = ExerciseLibrary.content([shown], query: ExerciseQuery(searchText: search), recentIDs: []).all
            #expect(found == [shown], "Searching \(search)")
        }
    }

    private func turkishTable() throws -> [String: String] {
        let path = try #require(Bundle.main.path(forResource: "Localizable", ofType: "strings",
                                                 inDirectory: nil, forLocalization: "tr"))
        return try #require(NSDictionary(contentsOfFile: path) as? [String: String])
    }
}
