import Foundation
import SwiftData

/// Reads and writes the single user profile (FR-SE-4).
protocol ProfileRepository {
    /// Returns the profile, creating an empty one the first time.
    func fetchOrCreate() throws -> Profile
    func save() throws

    /// The profile as plain values for the screens.
    func values() throws -> ProfileValues
    /// FR-SE-4: saves a new height in the profile and, in the same save, as a
    /// height measurement taken at `date`, so past body-fat values keep the
    /// height that was true then. Nil clears the profile height only.
    func setHeight(cm: Double?, at date: Date) throws
    func setBirthDate(_ date: Date?) throws
    func setSex(_ sex: Sex?) throws
}

final class SwiftDataProfileRepository: ProfileRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchOrCreate() throws -> Profile {
        var descriptor = FetchDescriptor<Profile>()
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first {
            return existing
        }
        let profile = Profile()
        context.insert(profile)
        try context.save()
        return profile
    }

    func save() throws {
        try context.save()
    }

    func values() throws -> ProfileValues {
        let profile = try fetchOrCreate()
        return ProfileValues(heightCm: profile.heightCm, birthDate: profile.birthDate, sex: profile.sex)
    }

    func setHeight(cm: Double?, at date: Date) throws {
        if let cm {
            guard cm.isFinite, ProfileRules.heightRangeCm.contains(cm) else { throw RepositoryError.invalidHeight }
        }
        let profile = try fetchOrCreate()
        guard profile.heightCm != cm else { return }
        profile.heightCm = cm
        if let cm {
            let measurement = Measurement(takenAt: date)
            measurement.heightCm = cm
            context.insert(measurement)
        }
        do {
            try context.save()
        } catch {
            // Leave nothing half-written: neither the profile nor the measurement.
            context.rollback()
            throw error
        }
    }

    func setBirthDate(_ date: Date?) throws {
        let profile = try fetchOrCreate()
        guard profile.birthDate != date else { return }
        profile.birthDate = date
        try context.save()
    }

    func setSex(_ sex: Sex?) throws {
        let profile = try fetchOrCreate()
        guard profile.sex != sex else { return }
        profile.sex = sex
        try context.save()
    }
}
