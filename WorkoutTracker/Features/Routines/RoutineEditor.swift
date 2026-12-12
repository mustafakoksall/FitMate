import Foundation
import Observation

/// The state behind one routine's screen (FR-RT-1, FR-RT-2). Every change goes
/// straight to the repository, which saves it at once, then the screen reloads
/// from storage so it always shows what is really saved.
@Observable
final class RoutineEditor {
    let routineID: UUID
    /// Nil once the routine has been deleted.
    private(set) var detail: RoutineDetail?
    /// A problem to show in an alert.
    var message: LocalizedStringResource?

    @ObservationIgnored private let routines: any RoutineRepository
    @ObservationIgnored private let didChange: () -> Void

    init(routineID: UUID, routines: any RoutineRepository, didChange: @escaping () -> Void) {
        self.routineID = routineID
        self.routines = routines
        self.didChange = didChange
        reload()
    }

    func reload() {
        do {
            detail = try routines.detail(id: routineID)
        } catch {
            assertionFailure("Loading the routine failed: \(error)")
        }
    }

    var isFull: Bool { (detail?.items.count ?? 0) >= RoutineRules.maxItems }

    @discardableResult
    func rename(to name: String) -> Bool {
        perform { try routines.rename(id: routineID, to: name) }
    }

    func addItem(exerciseID: UUID) {
        perform { try routines.addItem(routineID: routineID, exerciseID: exerciseID, plannedSetCount: nil) }
    }

    /// Nil clears the plan (FR-RT-2).
    func setPlannedSetCount(itemID: UUID, _ count: Int?) {
        perform { try routines.setPlannedSetCount(itemID: itemID, count) }
    }

    func deleteItem(id: UUID) {
        perform { try routines.deleteItem(id: id) }
    }

    func moveItems(to itemIDs: [UUID]) {
        perform { try routines.moveItems(routineID: routineID, to: itemIDs) }
    }

    /// Runs a change, shows any problem in an alert, then reloads this screen
    /// and the Workout tab. Returns false if the change was refused.
    @discardableResult
    private func perform(_ action: () throws -> Void) -> Bool {
        defer {
            reload()
            didChange()
        }
        do {
            try action()
            return true
        } catch {
            message = WorkoutMessage.text(for: error)
            return false
        }
    }
}
