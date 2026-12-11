import Foundation

// Domain layer: pure Swift. Rules for logging a workout (FR-WL-*, FR-CA-*).

/// FR-WL-4 and FR-WL-11 limits.
nonisolated enum SessionLimits {
    /// At most this many exercise entries per session.
    static let maxEntries = 50
    /// At most this many sets per session, over all entries.
    static let maxSets = 100
    /// A stopwatch stops here and asks for the real end time (24 hours).
    static let maxStopwatch: TimeInterval = 24 * 60 * 60
}

/// FR-WL-2: elapsed time always comes from stored timestamps and the clock,
/// never from counting ticks, so time spent suspended in the background still counts.
nonisolated enum SessionClock {
    /// Time since `start`, never below 0 and never above 24 hours (FR-WL-11).
    static func elapsed(since start: Date, now: Date) -> TimeInterval {
        min(max(0, now.timeIntervalSince(start)), SessionLimits.maxStopwatch)
    }

    /// When a session's stopwatch reaches 24 hours.
    static func limitDate(forStart start: Date) -> Date {
        start.addingTimeInterval(SessionLimits.maxStopwatch)
    }

    static func hasReachedLimit(start: Date, now: Date) -> Bool {
        now >= limitDate(forStart: start)
    }

    /// A cardio stopwatch (FR-CA-2): time already stored, plus the running part
    /// since `runningSince`. Capped at 24 hours like the session stopwatch.
    static func cardioElapsed(stored: TimeInterval?, runningSince: Date?, now: Date) -> TimeInterval {
        let running = runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return min((stored ?? 0) + running, SessionLimits.maxStopwatch)
    }

    /// When a running cardio stopwatch reaches 24 hours, or nil if it is not running.
    static func cardioLimitDate(stored: TimeInterval?, runningSince: Date?) -> Date? {
        guard let runningSince else { return nil }
        let remaining = max(0, SessionLimits.maxStopwatch - (stored ?? 0))
        return runningSince.addingTimeInterval(remaining)
    }
}

/// A duration split into hours, minutes and seconds, for the stopwatch text
/// and the three number fields of a typed duration.
nonisolated struct DurationParts: Equatable, Sendable {
    var hours: Int
    var minutes: Int
    var seconds: Int

    init(hours: Int, minutes: Int, seconds: Int) {
        self.hours = hours
        self.minutes = minutes
        self.seconds = seconds
    }

    /// Whole seconds only; a part-second is dropped, as a stopwatch does.
    init(totalSeconds: TimeInterval) {
        let whole = max(0, Int(totalSeconds.rounded(.down)))
        hours = whole / 3600
        minutes = whole % 3600 / 60
        seconds = whole % 60
    }

    var totalSeconds: TimeInterval { TimeInterval(hours * 3600 + minutes * 60 + seconds) }

    /// True when every part is in range: minutes and seconds 0 to 59, hours 0 or more.
    var isValid: Bool {
        hours >= 0 && (0..<60).contains(minutes) && (0..<60).contains(seconds)
    }

    /// Stopwatch text such as "1:02:03". Digits only, so it needs no translation.
    var clockText: String {
        String(format: "%d:%02d:%02d", hours, minutes, seconds)
    }

    /// Pace text such as "5:46" (minutes:seconds, minutes may exceed 59).
    var minutesSecondsText: String {
        String(format: "%d:%02d", hours * 60 + minutes, seconds)
    }
}

/// FR-WL-3: start and end times typed or edited by hand.
nonisolated enum SessionTimes {
    enum Problem: Error, Equatable, Sendable {
        case endNotAfterStart
        case inFuture
    }

    /// A small allowance so "now" picked in a date picker is never "in the future".
    static let futureTolerance: TimeInterval = 60

    static func problem(start: Date, end: Date, now: Date) -> Problem? {
        if end <= start { return .endNotAfterStart }
        if end > now.addingTimeInterval(futureTolerance) { return .inFuture }
        return nil
    }
}

/// FR-WL-5: what the user typed for a set, checked before saving.
nonisolated enum SetInput {
    enum Problem: Error, Equatable, Sendable {
        case repsMissing
        case repsNotWholeNumber
        case repsBelowOne
        case weightMissing
        case weightNotNumber
        case weightNegative
    }

    /// Reps and weight in the display unit, ready to convert and save.
    struct Parsed: Equatable, Sendable {
        var reps: Int
        var weight: Double
    }

    /// Parses the two fields. An empty field takes the hint's value (NFR-5: the
    /// last session's values are shown as hints, so one tap logs them again).
    /// A bodyweight set with no weight and no hint means "BW" with nothing added.
    /// `hint.weightKg` must already be in the display unit.
    static func parse(
        repsText: String,
        weightText: String,
        hint: SetValues?,
        isBodyweight: Bool
    ) -> Result<Parsed, Problem> {
        let repsTrimmed = repsText.trimmingCharacters(in: .whitespaces)
        let reps: Int
        if repsTrimmed.isEmpty {
            guard let hint else { return .failure(.repsMissing) }
            reps = hint.reps
        } else {
            guard let number = NumberInput.decimal(repsTrimmed) else { return .failure(.repsNotWholeNumber) }
            guard number.rounded() == number, let whole = Int(exactly: number) else {
                return .failure(.repsNotWholeNumber)
            }
            reps = whole
        }
        guard reps >= 1 else { return .failure(.repsBelowOne) }

        let weightTrimmed = weightText.trimmingCharacters(in: .whitespaces)
        let weight: Double
        if weightTrimmed.isEmpty {
            if let hint {
                weight = hint.weightKg
            } else if isBodyweight {
                weight = 0
            } else {
                return .failure(.weightMissing)
            }
        } else {
            guard let number = NumberInput.decimal(weightTrimmed) else { return .failure(.weightNotNumber) }
            weight = number
        }
        guard weight >= 0 else { return .failure(.weightNegative) }
        return .success(Parsed(reps: reps, weight: weight))
    }

    /// The rule storage enforces: whole reps of 1 or more, weight 0 or more.
    static func isValid(reps: Int, weightKg: Double) -> Bool {
        reps >= 1 && weightKg >= 0 && weightKg.isFinite
    }
}

/// Typed numbers. Both "62.5" and "62,5" are accepted, since Turkish uses a
/// comma for decimals (NFR-6) and a gym keypad may show either.
nonisolated enum NumberInput {
    static func decimal(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    /// A whole number such as minutes or seconds; empty counts as 0.
    static func wholeNumberOrZero(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return 0 }
        return Int(trimmed)
    }
}

/// NFR-5: the value shown as a hint for the next set of an exercise.
nonisolated enum SetHints {
    /// The same set number from the last session, if it had that many sets.
    /// Otherwise the set just logged in this session, then the last set of the last session.
    static func hint(forSetAt index: Int, lastSession: [SetValues], thisSession: [SetValues]) -> SetValues? {
        if lastSession.indices.contains(index) { return lastSession[index] }
        return thisSession.last ?? lastSession.last
    }
}

/// FR-CA-3: the cardio fields of an entry. Distance is required, the rest optional.
nonisolated struct CardioValues: Equatable, Sendable {
    var durationSeconds: Double?
    var distanceKm: Double?
    var paceSecondsPerKm: Double?
    var elevationGainM: Double?

    enum Problem: Error, Equatable, Sendable {
        case durationTooLong
        case durationNegative
        case distanceNotPositive
        case paceNotPositive
        case elevationNegative
    }

    /// Problems with the values given. A missing distance is not listed here:
    /// it is shown on the entry instead, since the user may type it later.
    var problems: [Problem] {
        var problems: [Problem] = []
        if let durationSeconds {
            if durationSeconds < 0 { problems.append(.durationNegative) }
            if durationSeconds > SessionLimits.maxStopwatch { problems.append(.durationTooLong) }
        }
        if let distanceKm, !(distanceKm > 0) { problems.append(.distanceNotPositive) }
        if let paceSecondsPerKm, !(paceSecondsPerKm > 0) { problems.append(.paceNotPositive) }
        if let elevationGainM, !(elevationGainM >= 0) { problems.append(.elevationNegative) }
        return problems
    }
}

/// How a set's weight is shown (FR-WL-6).
nonisolated enum SetLoad: Equatable, Sendable {
    /// A free-weight set: the logged weight.
    case weight(kg: Double)
    /// A bodyweight set: "BW + added", with the effective load beside it,
    /// or nil when no body weight is known yet (FR-WL-7).
    case bodyweight(addedKg: Double, effectiveKg: Double?)

    static func describe(exerciseType: ExerciseType, loggedWeightKg: Double, bodyWeightKg: Double?) -> SetLoad {
        switch exerciseType {
        case .bodyweight:
            return .bodyweight(
                addedKg: loggedWeightKg,
                effectiveKg: EffectiveLoad.load(exerciseType: .bodyweight, loggedWeightKg: loggedWeightKg, bodyWeightKg: bodyWeightKg)
            )
        case .freeWeight, .cardio:
            return .weight(kg: loggedWeightKg)
        }
    }
}

extension PersonalRecord {
    /// FR-WL-8: the sets that were a new max weight PR when they were logged.
    /// Walks every set of one exercise in time order; a set is a PR when its
    /// effective load beats every earlier set (ties keep the earlier PR).
    /// Bodyweight sets use the body weight on their session's start (section 6.1);
    /// sets with no known body weight are skipped.
    static func newPRSetIDs(
        _ records: [SetRecord],
        exerciseType: ExerciseType,
        bodyWeights: [BodyWeightSample]
    ) -> Set<UUID> {
        let logged: [LoggedSet] = records.compactMap { record in
            let bodyWeight = exerciseType == .bodyweight
                ? EffectiveLoad.bodyWeight(at: record.sessionStart, from: bodyWeights)
                : nil
            guard let load = EffectiveLoad.load(
                exerciseType: exerciseType, loggedWeightKg: record.weightKg, bodyWeightKg: bodyWeight
            ) else { return nil }
            return LoggedSet(id: record.id, sessionStart: record.sessionStart,
                             position: record.position, reps: record.reps, loadKg: load)
        }
        var best: Double?
        var result = Set<UUID>()
        for set in logged.sorted(by: { $0.isEarlier(than: $1) }) where best.map({ set.loadKg > $0 }) ?? true {
            result.insert(set.id)
            best = set.loadKg
        }
        return result
    }
}
