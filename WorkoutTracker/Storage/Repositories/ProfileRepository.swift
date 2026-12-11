import Foundation
import SwiftData

/// Reads and writes the single user profile (FR-SE-4).
protocol ProfileRepository {
    /// Returns the profile, creating an empty one the first time.
    func fetchOrCreate() throws -> Profile
    func save() throws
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
}
