#if os(macOS) && DEBUG
import AppKit
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import WorkoutTracker

/// NFR-4: any screen opens in under 1 second with 5 years of data (about
/// 1,000 sessions). Runs on a sample database file of its own, deleted afterwards.
@MainActor
@Suite(.serialized)
struct PerformanceTests {
    private static let limit: Duration = .seconds(1)

    @Test func everyScreenOpensInUnderOneSecond() async throws {
        let folder = URL.temporaryDirectory.appending(path: "Sample-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }

        let database = try await SampleDatabase.fill(in: folder)
        let settings = AppSettings(defaults: try #require(UserDefaults(suiteName: "performance-tests")))
        #expect(database.kind == .sample)

        // Launch: every store reads the database for the first time, then the first screen shows.
        var opened: AppStores?
        measure("Launch") {
            let stores = AppStores(database: database, locale: settings.locale)
            opened = stores
            show(RootView(), stores, settings)
        }
        let stores = try #require(opened)
        #expect(stores.workouts.finished.count == SampleDatabase.sessionCount)

        for section in AppSection.allCases {
            measure("\(section)") { show(NavigationStack { SectionView(section: section) }, stores, settings) }
        }

        // The Stats screen really read and calculated its data.
        #expect(!stores.stats.strength.bestLoads.isEmpty)
        stores.stats.range = .allTime
        measure("Stats, all time, bodyweight exercise") {
            stores.stats.exercise = stores.exercises.exercises.first { $0.type == .bodyweight && $0.isUsed }
            show(NavigationStack { StatsView() }, stores, settings)
        }
        for topic in StatsStore.Topic.allCases {
            measure("Stats, all time, \(topic)") {
                stores.stats.topic = topic
                show(NavigationStack { StatsView() }, stores, settings)
            }
        }
        measure("Stats, all time, body fat") {
            stores.stats.metric = .bodyFat
            show(NavigationStack { StatsView() }, stores, settings)
        }
        #expect(!stores.stats.bodyPoints.isEmpty && !stores.stats.cardio.paces.isEmpty)

        let workout = try #require(stores.workouts.finished.first { $0.setCount > 20 })
        measure("One workout") {
            show(NavigationStack { SessionView(sessionID: workout.id) }, stores, settings)
        }
        let editor = stores.workouts.makeEditor(sessionID: workout.id)
        let entry = try #require(editor.detail?.entries.first)
        measure("Logging a set") { editor.addSet(entryID: entry.id, reps: 5, weightKg: 100) }

        let record = try #require(stores.body.records.first)
        measure("One measurement") {
            show(NavigationStack { MeasurementDetailView(measurementID: record.id) }, stores, settings)
        }
        measure("Exercise picker") { show(ExercisePicker { _ in }, stores, settings) }
        measure("Routines") { show(NavigationStack { RoutinesView() }, stores, settings) }
        let routine = try #require(stores.workouts.routines.first)
        measure("One routine") {
            show(NavigationStack { RoutineEditorView(routineID: routine.id) }, stores, settings)
        }
        let exercise = try #require(stores.exercises.exercises.first { $0.isUsed })
        measure("One exercise") {
            show(NavigationStack { ExerciseDetailView(exerciseID: exercise.id) }, stores, settings)
        }
        measure("Settings") { show(SettingsView(), stores, settings) }
    }

    private func measure(_ name: String, _ work: () -> Void) {
        let time = ContinuousClock().measure(work)
        print("NFR-4 \(name): \(Int(time / .milliseconds(1))) ms")
        #expect(time < Self.limit, "\(name) took \(time)")
    }

    /// Puts a screen in a real window, runs its `onAppear` and draws it.
    private func show(_ screen: some View, _ stores: AppStores, _ settings: AppSettings) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(
            rootView: screen.environment(stores).appliesAppSettings().environment(settings)
        )
        window.orderBack(nil)
        window.layoutIfNeeded()
        // One turn of the run loop delivers onAppear and the update that follows it.
        RunLoop.main.run(until: .now)
        window.displayIfNeeded()
        window.close()
    }
}

/// The sample data itself.
@MainActor
struct SampleDatabaseTests {
    @Test func sampleDataIsSeparateAndCoversFiveYears() async throws {
        let folder = URL.temporaryDirectory.appending(path: "Sample-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date.now
        let database = try await SampleDatabase.fill(in: folder, now: now)

        // Its file is in its own folder, not the app's default database.
        let url = try #require(database.container.configurations.first?.url)
        #expect(url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL)

        let sessions = try database.sessions.finishedSummaries()
        #expect(sessions.count == 1_000)
        #expect(try database.sessions.runningSessionID() == nil)
        let newest = try #require(sessions.first?.startedAt)
        let oldest = try #require(sessions.last?.startedAt)
        #expect(newest < now)
        #expect(now.timeIntervalSince(oldest) > 4.9 * 365 * 86_400)

        // Every value obeys the app's own rules, so it exports and imports like real data.
        let records = try database.measurements.allValues()
        #expect(records.allSatisfy { MeasurementRules.problems($0, now: now).isEmpty })
        let backup = try database.backups.export(at: now)
        #expect(backup.sets.allSatisfy { SetInput.isValid(reps: $0.reps, weightKg: $0.weightKg) })
        try backup.validate()
        for activity in CardioActivity.allCases {
            #expect(try !database.sessions.cardioRecords(activity: activity).isEmpty)
        }
    }
}
#endif
