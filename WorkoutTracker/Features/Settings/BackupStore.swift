import Foundation
import Observation
import UniformTypeIdentifiers

/// Backup state for Settings (FR-SE-5 to FR-SE-7): makes the export files,
/// reads a chosen backup, and replaces the data once the user confirms.
@Observable
final class BackupStore {
    /// The kinds of file Settings can export.
    enum ExportKind {
        case backup, sessionsCSV, measurementsCSV
    }

    /// A backup that was read and checked, waiting for the user to confirm the replace.
    struct PendingImport: Identifiable {
        let id = UUID()
        let backup: BackupFile
    }

    /// When the last full JSON backup was saved. CSV files don't count: they can't be imported.
    private(set) var lastBackupAt: Date?
    var pendingImport: PendingImport?
    /// A result or problem to show in an alert.
    var message: LocalizedStringResource?

    @ObservationIgnored private let repository: any BackupRepository
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let didImport: () -> Void

    /// Kept in UserDefaults, not the database: it describes this device, and must
    /// not be overwritten by the date stored inside an imported backup.
    static let lastBackupKey = "backup.lastBackupAt"

    init(repository: any BackupRepository, defaults: UserDefaults = .standard, didImport: @escaping () -> Void = {}) {
        self.repository = repository
        self.defaults = defaults
        self.didImport = didImport
        lastBackupAt = defaults.object(forKey: Self.lastBackupKey) as? Date
    }

    /// FR-SE-7: never backed up, or more than 14 days ago.
    func isReminderDue(now: Date = .now) -> Bool {
        BackupReminder.isDue(lastBackup: lastBackupAt, now: now)
    }

    /// FR-SE-5: the file to hand to the save panel, or nil (with a message) if reading failed.
    func makeExport(_ kind: ExportKind, now: Date = .now) -> ExportFile? {
        do {
            let backup = try repository.export(at: now)
            let day = now.formatted(.iso8601.year().month().day())
            switch kind {
            case .backup:
                return ExportFile(data: try BackupCoding.encode(backup), contentType: .json,
                                  name: "WorkoutTracker Backup \(day)", kind: kind)
            case .sessionsCSV:
                return ExportFile(data: CSVExport.sessions(backup), contentType: .commaSeparatedText,
                                  name: "WorkoutTracker Sessions \(day)", kind: kind)
            case .measurementsCSV:
                return ExportFile(data: CSVExport.measurements(backup), contentType: .commaSeparatedText,
                                  name: "WorkoutTracker Measurements \(day)", kind: kind)
            }
        } catch {
            message = "The file could not be created."
            return nil
        }
    }

    /// Called when the save panel closes. Only a saved JSON backup updates the date.
    func exportFinished(_ kind: ExportKind, result: Result<URL, Error>, now: Date = .now) {
        switch result {
        case .success:
            guard kind == .backup else { return }
            lastBackupAt = now
            defaults.set(now, forKey: Self.lastBackupKey)
        case .failure(let error):
            if (error as? CocoaError)?.code == .userCancelled { return }
            message = "The file could not be saved."
        }
    }

    /// FR-SE-6, step 1: read and check the chosen file. Nothing changes yet.
    func readImport(from data: Data) {
        do {
            pendingImport = PendingImport(backup: try BackupCoding.decode(data))
        } catch {
            message = Self.text(for: error)
        }
    }

    /// FR-SE-6, step 1, from the file picker's URL.
    func readImport(from url: URL) {
        // Files picked outside the app's sandbox must be opened inside this scope.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        do {
            readImport(from: try Data(contentsOf: url))
        } catch {
            message = "The file could not be opened."
        }
    }

    /// FR-SE-6, step 2: the user confirmed, so replace all data with the backup.
    func confirmImport() {
        guard let pending = pendingImport else { return }
        pendingImport = nil
        do {
            try repository.replaceAll(with: pending.backup)
            message = "The backup was imported."
        } catch {
            message = "The backup could not be imported. Your data was not changed."
        }
        didImport()
    }

    static func text(for error: Error) -> LocalizedStringResource {
        switch error as? BackupError {
        case .notABackup:
            "This file is not a Workout Tracker backup."
        case .newerVersion:
            "This backup was made by a newer version of the app. Update the app to import it."
        case .brokenReferences:
            "This backup is damaged: some records point to data that is missing."
        case .unreadable, nil:
            "This file can't be read as a backup."
        }
    }
}

extension BackupStore {
    /// A store over in-memory sample data, for previews.
    static var preview: BackupStore { BackupStore(repository: PreviewData.backupRepository) }
}
