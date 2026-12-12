import Foundation
import Observation

/// The profile for Settings (FR-SE-4): height, birth date and sex, each saved
/// as soon as it changes (NFR-3).
@Observable
final class ProfileStore {
    private(set) var values = ProfileValues()
    /// A problem to show in an alert.
    var message: LocalizedStringResource?

    @ObservationIgnored private let repository: any ProfileRepository

    init(repository: any ProfileRepository) {
        self.repository = repository
        reload()
    }

    /// Reads the profile again, e.g. after a backup import replaced it.
    func reload() {
        do {
            values = try repository.values()
        } catch {
            assertionFailure("Loading the profile failed: \(error)")
        }
    }

    /// Also records a dated height measurement (FR-SE-4). Returns false if refused.
    @discardableResult
    func setHeight(cm: Double?, now: Date = .now) -> Bool {
        perform { try repository.setHeight(cm: cm, at: now) }
    }

    func setBirthDate(_ date: Date?) {
        perform { try repository.setBirthDate(date) }
    }

    func setSex(_ sex: Sex?) {
        perform { try repository.setSex(sex) }
    }

    @discardableResult
    private func perform(_ action: () throws -> Void) -> Bool {
        defer { reload() }
        do {
            try action()
            return true
        } catch RepositoryError.invalidHeight {
            message = "Height must be between \(Int(ProfileRules.heightRangeCm.lowerBound)) and \(Int(ProfileRules.heightRangeCm.upperBound)) cm."
            return false
        } catch {
            message = "The change could not be saved."
            return false
        }
    }
}

extension ProfileStore {
    /// A store over in-memory sample data, for previews.
    static var preview: ProfileStore { ProfileStore(repository: PreviewData.profileRepository) }
}
