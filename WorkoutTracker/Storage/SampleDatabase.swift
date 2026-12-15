#if DEBUG
import Foundation
import SwiftData

/// A separate test database with 5 years of made-up data (about 1,000 sessions),
/// for checking the charts and NFR-4 (every screen opens in under 1 second).
///
/// It lives in its own folder and file, so filling, changing or deleting it
/// never touches the user's data. Debug builds only.
enum SampleDatabase {
    static let sessionCount = 1_000
    static let years = 5

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "SampleDatabase", directoryHint: .isDirectory)
    }

    /// Replaces the sample database with a newly filled one and opens it.
    /// The data always ends yesterday, so every chart range has something to show.
    static func fill(progress: (Double) -> Void = { _ in }) async throws -> AppDatabase {
        try await fill(in: folder, progress: progress)
    }

    /// `folder` is deleted first, so it must be one used only for sample data.
    static func fill(
        in folder: URL,
        now: Date = .now,
        progress: (Double) -> Void = { _ in }
    ) async throws -> AppDatabase {
        let files = FileManager.default
        if files.fileExists(atPath: folder.path) { try files.removeItem(at: folder) }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // Filled through a container that is then let go, so the screens start from the file,
        // as they do after a launch, and not from rows still in memory.
        try await SampleDataWriter(container: ModelContainerFactory.make(at: storeURL(in: folder)), now: now)
            .write(progress: progress)
        return try open(in: folder)
    }

    static func open(in folder: URL) throws -> AppDatabase {
        AppDatabase(kind: .sample, container: try ModelContainerFactory.make(at: storeURL(in: folder)))
    }

    private static func storeURL(in folder: URL) -> URL {
        folder.appending(path: "Sample.store")
    }
}

/// Makes the same believable training history every time: four rotating workout
/// days, slow progress with good and bad days, and regular measurements.
private final class SampleDataWriter {
    private let container: ModelContainer
    private let context: ModelContext
    private let now: Date
    private var random = SeededRandom(seed: 2026)
    private let calendar = Calendar(identifier: .gregorian)

    init(container: ModelContainer, now: Date) {
        self.container = container
        self.now = now
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    /// One exercise of a workout day: where its weight starts and ends over the 5 years.
    private struct Plan {
        var name: String
        var startKg: Double
        var endKg: Double
        var reps: Int
    }

    private static let push = [
        Plan(name: "Barbell Bench Press", startKg: 45, endKg: 102.5, reps: 6),
        Plan(name: "Barbell Overhead Press", startKg: 27.5, endKg: 62.5, reps: 6),
        Plan(name: "Dumbbell Incline Bench Press", startKg: 14, endKg: 34, reps: 9),
        Plan(name: "Chest Dip", startKg: 0, endKg: 30, reps: 8),
        Plan(name: "Dumbbell Lateral Raise", startKg: 5, endKg: 14, reps: 14),
        Plan(name: "Cable Tricep Pushdown", startKg: 15, endKg: 40, reps: 12),
    ]
    private static let pull = [
        Plan(name: "Pull Up", startKg: 0, endKg: 25, reps: 6),
        Plan(name: "Barbell Bent Over Row", startKg: 40, endKg: 90, reps: 8),
        Plan(name: "Cable Lat Pulldown", startKg: 35, endKg: 77.5, reps: 10),
        Plan(name: "Cable Face Pull", startKg: 10, endKg: 27.5, reps: 15),
        Plan(name: "Barbell Curl", startKg: 17.5, endKg: 42.5, reps: 9),
        Plan(name: "Dumbbell Hammer Curl", startKg: 8, endKg: 20, reps: 10),
    ]
    private static let legs = [
        Plan(name: "Barbell Squat", startKg: 50, endKg: 140, reps: 5),
        Plan(name: "Barbell Romanian Deadlift", startKg: 45, endKg: 120, reps: 8),
        Plan(name: "Machine Leg Press", startKg: 80, endKg: 220, reps: 10),
        Plan(name: "Machine Lying Leg Curl", startKg: 20, endKg: 52.5, reps: 11),
        Plan(name: "Machine Standing Calf Raise", startKg: 40, endKg: 110, reps: 15),
        Plan(name: "Hanging Leg Raise", startKg: 0, endKg: 10, reps: 22),
    ]

    func write(progress: (Double) -> Void) async throws {
        try ExerciseSeeder.seedIfNeeded(context: context)
        let library = Dictionary(
            try context.fetch(FetchDescriptor<Exercise>()).map { ($0.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        func exercise(_ name: String) throws -> Exercise {
            guard let found = library[name] else { throw RepositoryError.notFound }
            return found
        }

        try writeRoutines(exercise)
        let start = calendar.date(byAdding: .year, value: -SampleDatabase.years, to: now) ?? now
        writeProfileAndMeasurements(from: start)

        // Evenly spread, ending yesterday.
        let end = now.addingTimeInterval(-86_400)
        let step = end.timeIntervalSince(start) / Double(SampleDatabase.sessionCount - 1)
        for index in 0..<SampleDatabase.sessionCount {
            let day = start.addingTimeInterval(step * Double(index))
            let hour = calendar.date(bySettingHour: 18, minute: random.int(0...59), second: 0, of: day) ?? day
            let startedAt = min(hour, end)
            let session = Session(startedAt: startedAt, endedAt: startedAt.addingTimeInterval(random.double(45...95) * 60))
            context.insert(session)

            let fraction = Double(index) / Double(SampleDatabase.sessionCount - 1)
            switch index % 4 {
            case 0: try writeWeights(Self.push, in: session, fraction: fraction, exercise)
            case 1: try writeWeights(Self.pull, in: session, fraction: fraction, exercise)
            case 2: try writeWeights(Self.legs, in: session, fraction: fraction, exercise)
            default: try writeCardio(day: index / 4, in: session, fraction: fraction, exercise)
            }
            if index % 25 == 24 {
                try context.save()
                progress(Double(index + 1) / Double(SampleDatabase.sessionCount))
                // Lets the app redraw its progress bar.
                await Task.yield()
            }
        }
        try context.save()
    }

    private func writeRoutines(_ exercise: (String) throws -> Exercise) throws {
        for (index, (name, plans)) in [("Push", Self.push), ("Pull", Self.pull), ("Legs", Self.legs)].enumerated() {
            let routine = Routine(name: name, sortIndex: index)
            context.insert(routine)
            for (position, plan) in plans.enumerated() {
                let item = RoutineItem(exercise: try exercise(plan.name), sortIndex: position, plannedSetCount: 4)
                context.insert(item)
                item.routine = routine
            }
        }
    }

    /// Quick progress at first, slower later, as training really goes.
    private func progressCurve(_ fraction: Double) -> Double { fraction.squareRoot() }

    private func writeWeights(
        _ plans: [Plan], in session: Session, fraction: Double, _ exercise: (String) throws -> Exercise
    ) throws {
        for (position, plan) in plans.enumerated() {
            let entry = ExerciseEntry(exercise: try exercise(plan.name), sortIndex: position)
            context.insert(entry)
            entry.session = session
            let target = plan.startKg + (plan.endKg - plan.startKg) * progressCurve(fraction)
            // A good or bad day: up to 6% lighter or heavier, on 2.5 kg plates.
            let working = max(0, (target * random.double(0.94...1.06) / 2.5).rounded() * 2.5)
            // Now and then a light day with many reps, which gives rough e1RMs (CALC-1).
            let isLightDay = random.int(0...11) == 0
            for setIndex in 0..<4 {
                let weight = isLightDay ? (working * 0.8 / 2.5).rounded() * 2.5 : working
                let reps = isLightDay ? random.int(14...18) : max(1, plan.reps + random.int(-2...2) - setIndex / 2)
                let set = WorkoutSet(sortIndex: setIndex, reps: reps, weightKg: weight)
                context.insert(set)
                set.entry = entry
            }
        }
    }

    private func writeCardio(
        day: Int, in session: Session, fraction: Double, _ exercise: (String) throws -> Exercise
    ) throws {
        // Distance in km, and seconds per km at the start and end of the 5 years.
        let activity: (name: String, distance: ClosedRange<Double>, from: Double, to: Double)
        switch day % 5 {
        case 0, 2: activity = ("Running", 4...12, 390, 300)
        case 1: activity = ("Cycling", 18...55, 165, 122)
        case 3: activity = ("Swimming", 0.8...2.4, 1_500, 1_080)
        default: activity = ("Walking", 3...9, 720, 640)
        }
        let entry = ExerciseEntry(exercise: try exercise(activity.name), sortIndex: 0)
        let distance = (random.double(activity.distance) * (0.7 + 0.3 * fraction) * 20).rounded() / 20
        let pace = activity.from + (activity.to - activity.from) * progressCurve(fraction)
        entry.distanceKm = distance
        // Pace is optional (FR-CA-3), so some entries have none.
        if random.int(0...9) != 0 { entry.paceSecondsPerKm = (pace * random.double(0.95...1.05)).rounded() }
        entry.durationSeconds = (distance * pace * random.double(1...1.06)).rounded()
        if activity.name != "Swimming" { entry.elevationGainM = random.double(0...180).rounded() }
        context.insert(entry)
        entry.session = session
    }

    private func writeProfileAndMeasurements(from start: Date) {
        let profile = Profile()
        profile.sex = .male
        profile.heightCm = 178
        profile.birthDate = calendar.date(byAdding: .year, value: -32, to: now)
        context.insert(profile)

        // Body weight twice a week, every circumference once a month.
        let end = now.addingTimeInterval(-86_400)
        let interval: TimeInterval = 3.5 * 86_400
        let count = Int(end.timeIntervalSince(start) / interval)
        for index in 0...count {
            let fraction = Double(index) / Double(max(1, count))
            // Slow waves of gaining and losing weight.
            let wave = sin(fraction * 5 * 2 * .pi)
            let takenAt = calendar.date(
                bySettingHour: 7, minute: 30, second: 0, of: start.addingTimeInterval(Double(index) * interval)
            ) ?? start
            let record = Measurement(takenAt: min(takenAt, end))
            func tenth(_ value: Double) -> Double { UnitConversion.roundedToTenth(value) }
            record.weightKg = tenth(76 + 5 * fraction + 2.5 * wave + random.double(-0.7...0.7))
            if index == 0 { record.heightCm = 178 }
            if index % 9 == 0 {
                let noise = { self.random.double(-0.4...0.4) }
                record.neckCm = tenth(37 + 2 * fraction + noise())
                record.shouldersCm = tenth(114 + 9 * fraction + noise())
                record.chestCm = tenth(96 + 9 * fraction + noise())
                record.waistCm = tenth(87 - 4 * fraction + 2 * wave + noise())
                record.hipsCm = tenth(97 + wave + noise())
                record.leftArmCm = tenth(32 + 5 * fraction + noise())
                record.rightArmCm = tenth(32.4 + 5 * fraction + noise())
                record.leftForearmCm = tenth(27 + 2 * fraction + noise())
                record.rightForearmCm = tenth(27.3 + 2 * fraction + noise())
                record.leftThighCm = tenth(54 + 6 * fraction + noise())
                record.rightThighCm = tenth(54.3 + 6 * fraction + noise())
                record.leftCalfCm = tenth(36 + 2 * fraction + noise())
                record.rightCalfCm = tenth(36.2 + 2 * fraction + noise())
            }
            context.insert(record)
        }
    }
}

/// A small repeatable random generator (SplitMix64), so every fill gives the same history.
private struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func int(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &self) }
    mutating func double(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &self) }
}
#endif
