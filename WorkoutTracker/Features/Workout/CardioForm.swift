import Foundation

/// The text in a cardio entry's fields (FR-CA-2 to FR-CA-4), kept apart from the
/// view so it can be tested.
///
/// It remembers the text it last showed from storage, so it can tell which fields
/// the user really edited. Only those are ever saved: a field left alone can never
/// write an old or rounded value over a newer one, such as the stopwatch's time.
/// It also remembers the units the text is written in, so text is always read back
/// in those same units, even if the setting has changed since (FR-SE-1).
struct CardioForm {
    struct Fields: Equatable {
        var hours = ""
        var minutes = ""
        var seconds = ""
        var distance = ""
        var paceMinutes = ""
        var paceSeconds = ""
        var speed = ""
        var elevation = ""

        // Fields that together make one stored value.
        fileprivate var duration: [String] { [hours, minutes, seconds] }
        fileprivate var pace: [String] { [paceMinutes, paceSeconds, speed] }
    }

    /// What is wrong with the text typed.
    struct Invalid: Error {
        var message: LocalizedStringResource
    }

    /// The text on screen, changed by typing.
    var fields = Fields()
    /// The text as last loaded or saved. A field that differs from it was edited.
    private var saved = Fields()
    private(set) var activity = CardioActivity.running
    /// The units `fields` is written in.
    private(set) var units = UnitSystem.metric

    var distanceUnit: DistanceUnit { DisplayUnits.distanceUnit(activity, units) }
    var paceStyle: PaceStyle { DisplayUnits.paceStyle(activity, units) }
    var elevationUnit: ElevationUnit { DisplayUnits.elevationUnit(units) }

    // MARK: Stored values → text

    /// Shows the stored values in `units`, replacing everything typed.
    mutating func load(_ cardio: CardioValues, activity: CardioActivity, units: UnitSystem, locale: Locale) {
        self.activity = activity
        self.units = units
        fields = text(for: cardio, locale: locale)
        saved = fields
    }

    /// Shows newly stored values, but keeps text the user is still editing.
    /// A running stopwatch owns the duration, so typed duration text is dropped.
    mutating func refresh(_ cardio: CardioValues, isStopwatchRunning: Bool, locale: Locale) {
        let latest = text(for: cardio, locale: locale)
        var updated = latest
        if fields.duration != saved.duration && !isStopwatchRunning {
            updated.hours = fields.hours
            updated.minutes = fields.minutes
            updated.seconds = fields.seconds
        }
        if fields.distance != saved.distance { updated.distance = fields.distance }
        if fields.pace != saved.pace {
            updated.paceMinutes = fields.paceMinutes
            updated.paceSeconds = fields.paceSeconds
            updated.speed = fields.speed
        }
        if fields.elevation != saved.elevation { updated.elevation = fields.elevation }
        fields = updated
        saved = latest
    }

    /// Call after the values were stored: nothing is left to save.
    mutating func markSaved() {
        saved = fields
    }

    private func text(for cardio: CardioValues, locale: Locale) -> Fields {
        var text = Fields()
        if let duration = cardio.durationSeconds {
            let parts = DurationParts(totalSeconds: duration)
            text.hours = "\(parts.hours)"
            text.minutes = String(format: "%02d", parts.minutes)
            text.seconds = String(format: "%02d", parts.seconds)
        }
        if let km = cardio.distanceKm {
            text.distance = UnitText.number(
                DisplayUnits.displayDistance(km: km, distanceUnit),
                fractionDigits: UnitText.distanceFractionDigits(distanceUnit), locale: locale
            )
        }
        if let pace = cardio.paceSecondsPerKm, let value = DisplayUnits.displayPace(secondsPerKm: pace, paceStyle) {
            if paceStyle.isSpeed {
                text.speed = UnitText.number(value, locale: locale)
            } else {
                let parts = DurationParts(totalSeconds: value.rounded())
                text.paceMinutes = "\(parts.hours * 60 + parts.minutes)"
                text.paceSeconds = String(format: "%02d", parts.seconds)
            }
        }
        if let metres = cardio.elevationGainM {
            text.elevation = UnitText.number(
                DisplayUnits.displayElevation(metres: metres, elevationUnit), fractionDigits: 0, locale: locale
            )
        }
        return text
    }

    // MARK: Text → stored values

    /// `stored` with the user's edits applied. Throws if an edited field is invalid,
    /// so nothing is saved until it is corrected.
    func values(over stored: CardioValues, isStopwatchRunning: Bool) throws(Invalid) -> CardioValues {
        var values = stored
        if fields.duration != saved.duration && !isStopwatchRunning { values.durationSeconds = try typedDuration() }
        if fields.distance != saved.distance { values.distanceKm = try typedDistance() }
        if fields.pace != saved.pace { values.paceSecondsPerKm = try typedPace() }
        if fields.elevation != saved.elevation { values.elevationGainM = try typedElevation() }
        return values
    }

    private func typedDuration() throws(Invalid) -> Double? {
        if Self.isBlank(fields.duration) { return nil }
        guard let h = NumberInput.wholeNumberOrZero(fields.hours),
              let m = NumberInput.wholeNumberOrZero(fields.minutes),
              let s = NumberInput.wholeNumberOrZero(fields.seconds),
              DurationParts(hours: h, minutes: m, seconds: s).isValid else {
            throw Invalid(message: "Duration: minutes and seconds must be whole numbers from 0 to 59.")
        }
        return DurationParts(hours: h, minutes: m, seconds: s).totalSeconds
    }

    private func typedDistance() throws(Invalid) -> Double? {
        if Self.isBlank([fields.distance]) { return nil }
        guard let typed = NumberInput.decimal(fields.distance), typed > 0 else {
            throw Invalid(message: "Distance must be a number more than 0.")
        }
        return DisplayUnits.kilometres(fromDisplay: typed, distanceUnit)
    }

    private func typedPace() throws(Invalid) -> Double? {
        if Self.isBlank(fields.pace) { return nil }
        if paceStyle.isSpeed {
            guard let typed = NumberInput.decimal(fields.speed), typed > 0,
                  let pace = DisplayUnits.secondsPerKm(fromDisplay: typed, paceStyle) else {
                throw Invalid(message: "Speed must be a number more than 0.")
            }
            return pace
        }
        guard let m = NumberInput.wholeNumberOrZero(fields.paceMinutes),
              let s = NumberInput.wholeNumberOrZero(fields.paceSeconds),
              m >= 0, (0..<60).contains(s), m * 60 + s > 0,
              let pace = DisplayUnits.secondsPerKm(fromDisplay: Double(m * 60 + s), paceStyle) else {
            throw Invalid(message: "Pace must be more than 0, with seconds from 0 to 59.")
        }
        return pace
    }

    private func typedElevation() throws(Invalid) -> Double? {
        if Self.isBlank([fields.elevation]) { return nil }
        guard let typed = NumberInput.decimal(fields.elevation), typed >= 0 else {
            throw Invalid(message: "Elevation gain must be a number, 0 or more.")
        }
        return DisplayUnits.metres(fromDisplay: typed, elevationUnit)
    }

    private static func isBlank(_ texts: [String]) -> Bool {
        texts.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}
