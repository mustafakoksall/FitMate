import Foundation
import SwiftData

/// Reads and writes routines (FR-RT-1, FR-RT-2).
protocol RoutineRepository {
    func all() throws -> [Routine]
    @discardableResult
    func create(name: String) throws -> Routine
    func rename(_ routine: Routine, to name: String) throws
    /// Saves the given order as the routines' new order.
    func reorder(_ routines: [Routine]) throws
    @discardableResult
    func duplicate(_ routine: Routine, name: String) throws -> Routine
    @discardableResult
    func addItem(to routine: Routine, exercise: Exercise, plannedSetCount: Int?) throws -> RoutineItem
    func deleteItem(_ item: RoutineItem) throws
    func delete(_ routine: Routine) throws

    /// Routines as plain values, in the user's order.
    func summaries() throws -> [RoutineSummary]
    /// A new routine from a list of exercises, e.g. "Save as routine" on Finish (FR-WL-1).
    @discardableResult
    func create(name: String, items: [(exerciseID: UUID, plannedSetCount: Int?)]) throws -> UUID
}

final class SwiftDataRoutineRepository: RoutineRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func all() throws -> [Routine] {
        try context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.sortIndex)]))
    }

    @discardableResult
    func create(name: String) throws -> Routine {
        let nextIndex = (try all().map(\.sortIndex).max() ?? -1) + 1
        let routine = Routine(name: name, sortIndex: nextIndex)
        context.insert(routine)
        try context.save()
        return routine
    }

    func rename(_ routine: Routine, to name: String) throws {
        routine.name = name
        try context.save()
    }

    func reorder(_ routines: [Routine]) throws {
        for (index, routine) in routines.enumerated() {
            routine.sortIndex = index
        }
        try context.save()
    }

    @discardableResult
    func duplicate(_ routine: Routine, name: String) throws -> Routine {
        let copy = try create(name: name)
        for item in routine.orderedItems {
            guard let exercise = item.exercise else { continue }
            let newItem = RoutineItem(exercise: exercise, sortIndex: item.sortIndex, plannedSetCount: item.plannedSetCount)
            context.insert(newItem)
            newItem.routine = copy
        }
        try context.save()
        return copy
    }

    @discardableResult
    func addItem(to routine: Routine, exercise: Exercise, plannedSetCount: Int? = nil) throws -> RoutineItem {
        let nextIndex = ((routine.items ?? []).map(\.sortIndex).max() ?? -1) + 1
        let item = RoutineItem(exercise: exercise, sortIndex: nextIndex, plannedSetCount: plannedSetCount)
        context.insert(item)
        item.routine = routine
        try context.save()
        return item
    }

    func deleteItem(_ item: RoutineItem) throws {
        context.delete(item)
        try context.save()
    }

    func delete(_ routine: Routine) throws {
        context.delete(routine)
        try context.save()
    }

    func summaries() throws -> [RoutineSummary] {
        try all().map { RoutineSummary(id: $0.id, name: $0.name, itemCount: $0.items?.count ?? 0) }
    }

    @discardableResult
    func create(name: String, items: [(exerciseID: UUID, plannedSetCount: Int?)]) throws -> UUID {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RepositoryError.invalidRoutineName }
        let routine = try create(name: trimmed)
        for (index, item) in items.enumerated() {
            var descriptor = FetchDescriptor<Exercise>(predicate: Exercise.matching(item.exerciseID))
            descriptor.fetchLimit = 1
            guard let exercise = try context.fetch(descriptor).first else { continue }
            let routineItem = RoutineItem(exercise: exercise, sortIndex: index, plannedSetCount: item.plannedSetCount)
            context.insert(routineItem)
            routineItem.routine = routine
        }
        try context.save()
        return routine.id
    }
}
