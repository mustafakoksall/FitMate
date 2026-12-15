import Foundation
import Observation

/// What the whole app shares: the settings and the open database's stores.
@Observable
final class AppModel {
    /// Units, language and theme (FR-SE-1 to FR-SE-3).
    let settings: AppSettings
    private(set) var stores: AppStores

    /// The user's own database. Kept open even while sample data is shown, so
    /// its file is never opened twice.
    @ObservationIgnored private let personal: AppDatabase

    init(personal: AppDatabase, settings: AppSettings) {
        self.personal = personal
        self.settings = settings
        stores = AppStores(database: personal, locale: settings.locale)
    }

    #if DEBUG
    /// How much of the sample data is written, 0 to 1, while it is being filled.
    private(set) var sampleProgress: Double?
    /// A problem to show in Settings.
    private(set) var sampleFailed = false

    var isShowingSampleData: Bool { stores.database.kind == .sample }

    /// Fills the separate sample database again and shows it in every screen.
    /// The user's own data stays untouched in its own file.
    func showSampleData() async {
        guard sampleProgress == nil else { return }
        sampleProgress = 0
        sampleFailed = false
        defer { sampleProgress = nil }
        do {
            let sample = try await SampleDatabase.fill { self.sampleProgress = $0 }
            // Exporting sample data must not count as a backup of the real data (FR-SE-7).
            let defaults = UserDefaults(suiteName: "sample-data") ?? .standard
            stores = AppStores(database: sample, locale: settings.locale, backupDefaults: defaults)
        } catch {
            sampleFailed = true
        }
    }

    func showPersonalData() {
        stores = AppStores(database: personal, locale: settings.locale)
    }
    #endif
}
