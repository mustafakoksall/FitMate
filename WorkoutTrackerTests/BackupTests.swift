import Foundation
import SwiftData
import Testing
@testable import WorkoutTracker

/// Backup export and import (FR-SE-5 to FR-SE-7) against in-memory databases.
@MainActor
struct BackupTests {
    /// Dates on whole milliseconds, as every date shown or typed in the app is.
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000.25)
    private let exportTime = Date(timeIntervalSince1970: 1_800_500_000.5)

    /// Fills a database with every record type, every optional field both set
    /// and empty, a hidden exercise, a running session and a routine item whose
    /// exercise was deleted. Returns the source container.
    private func makeFullDatabase() throws -> ModelContainer {
        let container = try ModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        // The real built-in library and muscle regions, as on a first launch.
        try ExerciseSeeder.seedIfNeeded(context: context)
        let muscles = try context.fetch(FetchDescriptor<Muscle>())
        let chest = try #require(muscles.first { $0.region == .chest })
        let triceps = try #require(muscles.first { $0.region == .triceps })

        // A custom exercise with a comma and a quote in its name (for the CSV), and a hidden one.
        let press = Exercise(name: "Close-grip press, \"paused\"", type: .freeWeight, equipment: .barbell)
        context.insert(press)
        context.insert(ExerciseMuscle(exercise: press, muscle: chest, role: .secondary))
        context.insert(ExerciseMuscle(exercise: press, muscle: triceps, role: .primary))
        let dips = Exercise(name: "Ring dips", type: .bodyweight, equipment: .bodyweight)
        dips.isHidden = true
        context.insert(dips)
        let row = Exercise(name: "Rowing", type: .cardio, equipment: .other, cardioActivity: .running)
        context.insert(row)
        let gone = Exercise(name: "Deleted later", type: .freeWeight, equipment: .dumbbell)
        context.insert(gone)

        let routine = Routine(name: "Push day", sortIndex: 2)
        context.insert(routine)
        let item1 = RoutineItem(exercise: press, sortIndex: 0, plannedSetCount: 4)
        let item2 = RoutineItem(exercise: dips, sortIndex: 1)
        let item3 = RoutineItem(exercise: gone, sortIndex: 2, plannedSetCount: 2)
        for item in [item1, item2, item3] {
            context.insert(item)
            item.routine = routine
        }

        // A finished session with weight sets and a cardio entry.
        let finished = Session(startedAt: t0, endedAt: t0.addingTimeInterval(3_600.125))
        context.insert(finished)
        let pressEntry = ExerciseEntry(exercise: press, sortIndex: 0)
        context.insert(pressEntry)
        pressEntry.session = finished
        for (index, (reps, kg)) in [(8, 60.0), (6, 72.5), (3, 80.25)].enumerated() {
            let set = WorkoutSet(sortIndex: index, reps: reps, weightKg: kg)
            context.insert(set)
            set.entry = pressEntry
        }
        let dipsEntry = ExerciseEntry(exercise: dips, sortIndex: 1)
        context.insert(dipsEntry)
        dipsEntry.session = finished
        let dipSet = WorkoutSet(sortIndex: 0, reps: 12, weightKg: 0)
        context.insert(dipSet)
        dipSet.entry = dipsEntry
        let cardio = ExerciseEntry(exercise: row, sortIndex: 2)
        context.insert(cardio)
        cardio.session = finished
        cardio.durationSeconds = 1_234.5
        cardio.distanceKm = 5.25
        cardio.paceSecondsPerKm = 235.125
        cardio.elevationGainM = 0

        // A running session (no end) with a cardio stopwatch going.
        let running = Session(startedAt: t0.addingTimeInterval(86_400))
        context.insert(running)
        let runningCardio = ExerciseEntry(exercise: row, sortIndex: 0)
        context.insert(runningCardio)
        runningCardio.session = running
        runningCardio.cardioStartedAt = t0.addingTimeInterval(86_460.5)

        // One measurement with every field, one with only a weight.
        let full = WorkoutTracker.Measurement(takenAt: t0.addingTimeInterval(-3_600))
        full.weightKg = 82.4; full.heightCm = 181; full.neckCm = 39.5; full.shouldersCm = 120
        full.chestCm = 104; full.waistCm = 84.5; full.hipsCm = 98; full.leftArmCm = 36.5
        full.rightArmCm = 37; full.leftForearmCm = 30; full.rightForearmCm = 30.5
        full.leftThighCm = 58; full.rightThighCm = 58.5; full.leftCalfCm = 38; full.rightCalfCm = 38.25
        context.insert(full)
        let weightOnly = WorkoutTracker.Measurement(takenAt: t0.addingTimeInterval(7_200))
        weightOnly.weightKg = 81.9
        context.insert(weightOnly)

        let profile = Profile()
        profile.heightCm = 181
        profile.birthDate = Date(timeIntervalSince1970: 631_152_000)
        profile.sex = .male
        context.insert(profile)
        try context.save()

        // Deleting the exercise leaves its routine item with no exercise (nullify).
        context.delete(gone)
        try context.save()
        return container
    }

    private func export(_ container: ModelContainer) throws -> BackupFile {
        try SwiftDataBackupRepository(context: ModelContext(container)).export(at: exportTime)
    }

    // MARK: Round trip

    @Test func exportThenImportGivesBackIdenticalData() throws {
        let source = try makeFullDatabase()
        let original = try export(source)

        // Make sure the comparison covers every table and the tricky cases.
        #expect(original.muscles.count == MuscleRegion.allCases.count)
        #expect(original.exercises.count > 3)
        #expect(original.exercises.contains { $0.isHidden })
        #expect(!original.exerciseMuscles.isEmpty)
        #expect(original.routines.count == 1)
        #expect(original.routineItems.count == 3)
        #expect(original.routineItems.contains { $0.exerciseID == nil })
        #expect(original.sessions.count == 2)
        #expect(original.sessions.contains { $0.endedAt == nil })
        #expect(original.entries.count == 4)
        #expect(original.sets.count == 4)
        #expect(original.measurements.count == 2)
        #expect(original.profile != nil)

        // Through the file bytes, into a different database that already has its own data.
        let data = try BackupCoding.encode(original)
        let target = try ModelContainerFactory.make(inMemory: true)
        let targetContext = ModelContext(target)
        try ExerciseSeeder.seedIfNeeded(context: targetContext)
        _ = try SwiftDataSessionRepository(context: targetContext).create(startedAt: t0, endedAt: nil)
        try SwiftDataBackupRepository(context: targetContext).replaceAll(with: try BackupCoding.decode(data))

        // Read back through a fresh context, so nothing comes from memory caches.
        let restored = try export(target)
        #expect(restored == original)
        // The same data always gives the same file, byte for byte.
        #expect(try BackupCoding.encode(restored) == data)
    }

    @Test func importedRecordsKeepTheirValuesAndLinks() throws {
        let source = try makeFullDatabase()
        let target = try ModelContainerFactory.make(inMemory: true)
        try SwiftDataBackupRepository(context: ModelContext(target))
            .replaceAll(with: try BackupCoding.decode(try BackupCoding.encode(try export(source))))

        let context = ModelContext(target)
        let sessions = try context.fetch(FetchDescriptor<Session>(sortBy: [SortDescriptor(\.startedAt)]))
        #expect(sessions.map(\.startedAt) == [t0, t0.addingTimeInterval(86_400)])
        #expect(sessions[0].endedAt == t0.addingTimeInterval(3_600.125))
        #expect(sessions[1].endedAt == nil)
        let entries = sessions[0].orderedEntries
        #expect(entries.map { $0.exercise?.name } == ["Close-grip press, \"paused\"", "Ring dips", "Rowing"])
        #expect(entries[0].orderedSets.map(\.weightKg) == [60, 72.5, 80.25])
        #expect(entries[0].orderedSets.map(\.reps) == [8, 6, 3])
        #expect(entries[2].paceSecondsPerKm == 235.125)
        #expect(sessions[1].orderedEntries.first?.cardioStartedAt == t0.addingTimeInterval(86_460.5))

        let press = try #require(entries[0].exercise)
        #expect(Set((press.muscles ?? []).compactMap { $0.muscle?.region }) == [.chest, .triceps])
        #expect(entries[1].exercise?.isHidden == true)

        let routine = try #require(try context.fetch(FetchDescriptor<Routine>()).first)
        #expect(routine.orderedItems.map { $0.exercise?.name } == ["Close-grip press, \"paused\"", "Ring dips", nil])
        #expect(routine.orderedItems.map(\.plannedSetCount) == [4, nil, 2])

        let profile = try #require(try context.fetch(FetchDescriptor<Profile>()).first)
        #expect(profile.sex == .male)
        #expect(profile.birthDate == Date(timeIntervalSince1970: 631_152_000))
    }

    @Test func importReplacesAllCurrentData() throws {
        let source = try makeFullDatabase()
        let backup = try export(source)

        let target = try ModelContainerFactory.make(inMemory: true)
        let context = ModelContext(target)
        try ExerciseSeeder.seedIfNeeded(context: context)
        let extra = try SwiftDataSessionRepository(context: context).create(startedAt: t0.addingTimeInterval(-99), endedAt: nil)
        try SwiftDataMeasurementRepository(context: context).recordBodyWeight(kg: 70, at: t0)
        let extraID = extra.id

        try SwiftDataBackupRepository(context: context).replaceAll(with: backup)

        let fresh = ModelContext(target)
        let sessionIDs = try fresh.fetch(FetchDescriptor<Session>()).map(\.id)
        #expect(!sessionIDs.contains(extraID))
        #expect(Set(sessionIDs) == Set(backup.sessions.map(\.id)))
        #expect(try fresh.fetchCount(FetchDescriptor<WorkoutTracker.Measurement>()) == 2)
        // The built-in library is not doubled: only the backup's copy is left.
        #expect(try fresh.fetchCount(FetchDescriptor<Exercise>()) == backup.exercises.count)
        #expect(try fresh.fetchCount(FetchDescriptor<Muscle>()) == MuscleRegion.allCases.count)
    }

    // MARK: Refused files

    @Test func refusesFilesThatAreNotBackups() throws {
        #expect(throws: BackupError.unreadable) { try BackupCoding.decode(Data("not json".utf8)) }
        #expect(throws: BackupError.notABackup) { try BackupCoding.decode(Data(#"{"name":"x"}"#.utf8)) }
        #expect(throws: BackupError.newerVersion(99)) {
            try BackupCoding.decode(Data(#"{"app":"WorkoutTracker","formatVersion":99}"#.utf8))
        }
        #expect(throws: BackupError.unreadable) {
            try BackupCoding.decode(Data(#"{"app":"WorkoutTracker","formatVersion":1}"#.utf8))
        }
    }

    @Test func refusesBrokenLinksAndLeavesDataUnchanged() throws {
        var backup = BackupFile(exportedAt: exportTime)
        backup.sets = [WorkoutSetRecord(id: UUID(), entryID: UUID(), sortIndex: 0, reps: 5, weightKg: 50)]
        #expect(throws: BackupError.brokenReferences) { try BackupCoding.decode(try BackupCoding.encode(backup)) }

        let duplicate = UUID()
        var twice = BackupFile(exportedAt: exportTime)
        twice.sessions = [SessionRecord(id: duplicate, startedAt: t0), SessionRecord(id: duplicate, startedAt: t0)]
        #expect(throws: BackupError.brokenReferences) { try twice.validate() }

        let target = try makeFullDatabase()
        let before = try export(target)
        #expect(throws: BackupError.brokenReferences) {
            try SwiftDataBackupRepository(context: ModelContext(target)).replaceAll(with: backup)
        }
        #expect(try export(target) == before)
    }

    // MARK: Dates

    @Test func datesAreISO8601UTCWithMilliseconds() {
        let date = Date(timeIntervalSince1970: 1_800_000_000.25)
        #expect(BackupDate.string(from: date) == "2027-01-15T08:00:00.250Z")
        #expect(BackupDate.date(from: "2027-01-15T08:00:00.250Z") == date)
        #expect(BackupDate.date(from: "2027-01-15T08:00:00Z") == Date(timeIntervalSince1970: 1_800_000_000))
        // Smaller than a millisecond is rounded to the nearest millisecond.
        #expect(BackupDate.string(from: Date(timeIntervalSince1970: 1_800_000_000.0006)) == "2027-01-15T08:00:00.001Z")
        #expect(BackupDate.date(from: "15/01/2027") == nil)
        #expect(BackupDate.date(from: "2027-01-15T08:00:00.abcZ") == nil)
    }

    // MARK: Reminder (FR-SE-7)

    @Test func reminderShowsAfterFourteenDaysOrWithNoBackup() {
        let now = t0
        #expect(BackupReminder.isDue(lastBackup: nil, now: now))
        #expect(!BackupReminder.isDue(lastBackup: now.addingTimeInterval(-86_400), now: now))
        #expect(!BackupReminder.isDue(lastBackup: now.addingTimeInterval(-14 * 86_400), now: now))
        #expect(BackupReminder.isDue(lastBackup: now.addingTimeInterval(-14 * 86_400 - 1), now: now))
    }

    @Test func onlyASavedJSONBackupUpdatesTheLastBackupDate() throws {
        let defaults = try #require(UserDefaults(suiteName: "BackupTests-\(UUID().uuidString)"))
        let container = try ModelContainerFactory.make(inMemory: true)
        let store = BackupStore(repository: SwiftDataBackupRepository(context: ModelContext(container)), defaults: defaults)
        #expect(store.lastBackupAt == nil)
        #expect(store.isReminderDue(now: t0))

        let url = URL(fileURLWithPath: "/tmp/x")
        store.exportFinished(.sessionsCSV, result: .success(url), now: t0)
        #expect(store.lastBackupAt == nil)
        store.exportFinished(.backup, result: .failure(CocoaError(.userCancelled)), now: t0)
        #expect(store.lastBackupAt == nil)
        #expect(store.message == nil)

        store.exportFinished(.backup, result: .success(url), now: t0)
        #expect(store.lastBackupAt == t0)
        #expect(!store.isReminderDue(now: t0.addingTimeInterval(86_400)))
        // Survives a restart: a new store reads the same date.
        #expect(BackupStore(repository: SwiftDataBackupRepository(context: ModelContext(container)), defaults: defaults).lastBackupAt == t0)
    }

    @Test func storeAsksBeforeReplacing() throws {
        let source = try makeFullDatabase()
        let data = try BackupCoding.encode(try export(source))
        let target = try ModelContainerFactory.make(inMemory: true)
        var reloads = 0
        let store = BackupStore(
            repository: SwiftDataBackupRepository(context: ModelContext(target)),
            defaults: try #require(UserDefaults(suiteName: "BackupTests-\(UUID().uuidString)")),
            didImport: { reloads += 1 }
        )

        store.readImport(from: data)
        // Read and checked, but nothing replaced until the user confirms.
        #expect(store.pendingImport != nil)
        #expect(try ModelContext(target).fetchCount(FetchDescriptor<Session>()) == 0)

        store.confirmImport()
        #expect(store.pendingImport == nil)
        #expect(reloads == 1)
        #expect(try ModelContext(target).fetchCount(FetchDescriptor<Session>()) == 2)

        store.readImport(from: Data("{}".utf8))
        #expect(store.pendingImport == nil)
        #expect(store.message != nil)
    }

    // MARK: CSV (FR-SE-5)

    @Test func sessionsCSVHasOneRowPerSetAndCardioEntry() throws {
        let backup = try export(try makeFullDatabase())
        let data = CSVExport.sessions(backup)
        // A UTF-8 byte order mark, then the header.
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        let text = try #require(String(data: data.dropFirst(3), encoding: .utf8))
        #expect(text.hasPrefix("session_id,session_start,session_end,exercise,"))
        let lines = text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        // Header + 3 press sets + 1 dip set + 1 cardio entry, then the running session's cardio entry.
        #expect(lines.count == 7)
        #expect(lines[1].contains(",2027-01-15T08:00:00.250Z,2027-01-15T09:00:00.375Z,\"Close-grip press, \"\"paused\"\"\",freeWeight,1,1,8,60,,,,"))
        #expect(lines[3].hasSuffix(",3,3,80.25,,,,"))
        #expect(lines[5].hasSuffix(",Rowing,cardio,3,,,,1234.5,5.25,235.125,0"))
        #expect(lines[6].contains(",2027-01-16T08:00:00.250Z,,Rowing,cardio,1,"))
    }

    @Test func csvNumbersAreRoundedToThreeDecimals() {
        #expect(CSVExport.number(2281.7751619815826) == "2281.775")
        #expect(CSVExport.number(0.1 + 0.2) == "0.3")
        #expect(CSVExport.number(59.9996) == "60")
        #expect(CSVExport.number(80.25) == "80.25")
        #expect(CSVExport.number(60) == "60")
        #expect(CSVExport.number(nil) == "")
        #expect(CSVExport.number(.infinity) == "")
    }

    @Test func measurementsCSVHasEveryColumn() throws {
        let backup = try export(try makeFullDatabase())
        let text = try #require(String(data: CSVExport.measurements(backup).dropFirst(3), encoding: .utf8))
        let lines = text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines.count == 3)
        #expect(lines[0] == CSVExport.measurementHeader.joined(separator: ","))
        #expect(lines[1].hasSuffix(",2027-01-15T07:00:00.250Z,82.4,181,39.5,120,104,84.5,98,36.5,37,30,30.5,58,58.5,38,38.25"))
        #expect(lines[2].hasSuffix(",2027-01-15T10:00:00.250Z,81.9,,,,,,,,,,,,,,"))
    }
}
