import Foundation
import SwiftData

/// Reads and writes routines (FR-RT-1, FR-RT-2). Every write is saved at once.
protocol RoutineRepository {
    // MARK: Row-based API (tests, previews)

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

    // MARK: Value-based API (screens)

    /// Routines as plain values, in the user's order.
    func summaries() throws -> [RoutineSummary]
    /// Every routine with its items, in the user's order.
    func details() throws -> [RoutineDetail]
    func detail(id: UUID) throws -> RoutineDetail?
    /// A new routine from a list of exercises, e.g. "Save as routine" on Finish (FR-WL-1).
    /// With no items it is an empty routine, filled in afterwards.
    @discardableResult
    func create(name: String, items: [(exerciseID: UUID, plannedSetCount: Int?)]) throws -> UUID
    func rename(id: UUID, to name: String) throws
    /// A copy with the same items and planned set counts, placed last.
    @discardableResult
    func duplicate(id: UUID, name: String) throws -> UUID
    /// Deletes the routine and its items; the exercises stay in the library.
    func delete(id: UUID) throws
    /// Saves `routineIDs` as the routines' new order.
    func move(to routineIDs: [UUID]) throws
    @discardableResult
    func addItem(routineID: UUID, exerciseID: UUID, plannedSetCount: Int?) throws -> UUID
    /// Nil clears the plan.
    func setPlannedSetCount(itemID: UUID, _ count: Int?) throws
    func deleteItem(id: UUID) throws
    /// Saves `itemIDs` as the routine's new item order.
    func moveItems(routineID: UUID, to itemIDs: [UUID]) throws
}

final class SwiftDataRoutineRepository: RoutineRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: Row-based API

    func all() throws -> [Routine] {
        try context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.sortIndex)]))
    }

    @discardableResult
    func create(name: String) throws -> Routine {
        guard let name = RoutineRules.name(name) else { throw RepositoryError.invalidRoutineName }
        let nextIndex = (try all().map(\.sortIndex).max() ?? -1) + 1
        let routine = Routine(name: name, sortIndex: nextIndex)
        context.insert(routine)
        try context.save()
        return routine
    }

    func rename(_ routine: Routine, to name: String) throws {
        guard let name = RoutineRules.name(name) else { throw RepositoryError.invalidRoutineName }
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
        for (index, item) in Self.liveItems(of: routine).enumerated() {
            guard let exercise = item.exercise else { continue }
            let newItem = RoutineItem(exercise: exercise, sortIndex: index, plannedSetCount: item.plannedSetCount)
            context.insert(newItem)
            newItem.routine = copy
        }
        try context.save()
        return copy
    }

    @discardableResult
    func addItem(to routine: Routine, exercise: Exercise, plannedSetCount: Int? = nil) throws -> RoutineItem {
        guard RoutineRules.isValid(plannedSetCount: plannedSetCount) else { throw RepositoryError.invalidPlannedSetCount }
        guard Self.liveItems(of: routine).count < RoutineRules.maxItems else { throw RepositoryError.tooManyRoutineItems }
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

    // MARK: Value-based API

    func summaries() throws -> [RoutineSummary] {
        try all().map { RoutineSummary(id: $0.id, name: $0.name, itemCount: Self.liveItems(of: $0).count) }
    }

    func details() throws -> [RoutineDetail] {
        try all().map(Self.detail(of:))
    }

    func detail(id: UUID) throws -> RoutineDetail? {
        var descriptor = FetchDescriptor<Routine>(predicate: Routine.matching(id))
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first.map(Self.detail(of:))
    }

    @discardableResult
    func create(name: String, items: [(exerciseID: UUID, plannedSetCount: Int?)]) throws -> UUID {
        let routine = try create(name: name)
        var index = 0
        for item in items where index < RoutineRules.maxItems {
            guard let exercise = try? find(Exercise.self, id: item.exerciseID) else { continue }
            let routineItem = RoutineItem(
                exercise: exercise, sortIndex: index,
                plannedSetCount: RoutineRules.clamped(plannedSetCount: item.plannedSetCount)
            )
            context.insert(routineItem)
            routineItem.routine = routine
            index += 1
        }
        try context.save()
        return routine.id
    }

    func rename(id: UUID, to name: String) throws {
        try rename(find(Routine.self, id: id), to: name)
    }

    @discardableResult
    func duplicate(id: UUID, name: String) throws -> UUID {
        try duplicate(find(Routine.self, id: id), name: name).id
    }

    func delete(id: UUID) throws {
        try delete(find(Routine.self, id: id))
    }

    func move(to routineIDs: [UUID]) throws {
        let routines = try all()
        // Only a reordering of the same routines is accepted.
        guard Set(routineIDs) == Set(routines.map(\.id)), routineIDs.count == routines.count else {
            throw RepositoryError.notFound
        }
        let position = Dictionary(uniqueKeysWithValues: routineIDs.enumerated().map { ($1, $0) })
        for routine in routines {
            routine.sortIndex = position[routine.id] ?? routine.sortIndex
        }
        try context.save()
    }

    @discardableResult
    func addItem(routineID: UUID, exerciseID: UUID, plannedSetCount: Int?) throws -> UUID {
        let routine = try find(Routine.self, id: routineID)
        let exercise = try find(Exercise.self, id: exerciseID)
        return try addItem(to: routine, exercise: exercise, plannedSetCount: plannedSetCount).id
    }

    func setPlannedSetCount(itemID: UUID, _ count: Int?) throws {
        guard RoutineRules.isValid(plannedSetCount: count) else { throw RepositoryError.invalidPlannedSetCount }
        let item = try find(RoutineItem.self, id: itemID)
        item.plannedSetCount = count
        try context.save()
    }

    func deleteItem(id: UUID) throws {
        try deleteItem(find(RoutineItem.self, id: id))
    }

    func moveItems(routineID: UUID, to itemIDs: [UUID]) throws {
        let routine = try find(Routine.self, id: routineID)
        let items = routine.items ?? []
        // Only a reordering of the same items is accepted.
        guard Set(itemIDs) == Set(items.map(\.id)), itemIDs.count == items.count else {
            throw RepositoryError.notFound
        }
        let position = Dictionary(uniqueKeysWithValues: itemIDs.enumerated().map { ($1, $0) })
        for item in items {
            item.sortIndex = position[item.id] ?? item.sortIndex
        }
        try context.save()
    }

    // MARK: Helpers

    /// Items whose exercise still exists. Deleting an exercise leaves its item
    /// with no exercise (nullify); such an item is skipped everywhere.
    private static func liveItems(of routine: Routine) -> [RoutineItem] {
        routine.orderedItems.filter { $0.exercise != nil }
    }

    private static func detail(of routine: Routine) -> RoutineDetail {
        RoutineDetail(
            id: routine.id,
            name: routine.name,
            items: liveItems(of: routine).compactMap { item in
                guard let exercise = item.exercise else { return nil }
                return RoutineItemDetail(
                    id: item.id,
                    exerciseID: exercise.id,
                    exerciseName: exercise.name,
                    exerciseType: exercise.type,
                    plannedSetCount: item.plannedSetCount
                )
            }
        )
    }

    private func find<Model: PersistentModel & Identified>(_ type: Model.Type, id: UUID) throws -> Model {
        var descriptor = FetchDescriptor<Model>(predicate: Model.matching(id))
        descriptor.fetchLimit = 1
        guard let model = try context.fetch(descriptor).first else { throw RepositoryError.notFound }
        return model
    }
}
