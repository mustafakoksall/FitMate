import Foundation
import Testing
@testable import WorkoutTracker

/// The body map drawings and what a tap on them means (FR-EX-1, FR-EX-2).
@MainActor
struct BodyMapTests {
    private nonisolated static let figures: [(Sex, BodyView)] = Sex.allCases.flatMap { sex in BodyView.allCases.map { (sex, $0) } }

    /// Every drawing has exactly the D-3 regions of its side, each made of closed shapes.
    @Test(arguments: figures)
    func drawingHasEveryRegionOnce(sex: Sex, view: BodyView) throws {
        let figure = try BodyMapFigure.load(sex: sex, view: view)
        let expected = MuscleRegion.allCases.filter { $0.views.contains(view) }
        #expect(figure.regions.count == expected.count)
        #expect(Set(figure.regions.map(\.muscle)) == Set(expected))
        for region in figure.regions {
            let moves = region.path.commands.filter { if case .move = $0 { true } else { false } }
            #expect(region.path.polygons.count == moves.count, "\(region.muscle) has an open shape")
            #expect(!region.path.polygons.isEmpty)
        }
    }

    /// Tapping the middle of each shape, left and right, picks that muscle.
    @Test(arguments: figures)
    func tappingInsideARegionPicksIt(sex: Sex, view: BodyView) throws {
        let figure = try BodyMapFigure.load(sex: sex, view: view)
        for region in figure.regions {
            for polygon in region.path.polygons {
                let middle = CGPoint(
                    x: polygon.map(\.x).reduce(0, +) / Double(polygon.count),
                    y: polygon.map(\.y).reduce(0, +) / Double(polygon.count)
                )
                #expect(figure.muscle(at: middle, reach: 0) == region.muscle)
            }
        }
    }

    /// A near miss still picks a thin region; a tap far from any muscle picks nothing.
    @Test func nearMissesCount() throws {
        let square = "M0 0 L10 0 L10 10 L0 10 Z"
        let far = "M40 0 L50 0 L50 10 L40 10 Z"
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 50">
              <path id="outline" d="\(square)"/><path id="biceps" d="\(square)"/><path id="chest" d="\(far)"/>
            </svg>
            """
        let figure = try BodyMapFigure(svg: Data(svg.utf8))
        #expect(figure.size == CGSize(width: 100, height: 50))
        #expect(figure.muscle(at: CGPoint(x: 18, y: 5), reach: 22) == .biceps)
        #expect(figure.muscle(at: CGPoint(x: 32, y: 5), reach: 22) == .chest)
        #expect(figure.muscle(at: CGPoint(x: 18, y: 5), reach: 5) == nil)
        #expect(figure.muscle(at: CGPoint(x: 90, y: 45), reach: 22) == nil)
    }

    @Test func badDrawingsAreRefused() {
        #expect(throws: BodyMapPath.ParseError.unsupportedCommand("C")) { try BodyMapPath(svg: "M0 0 C1 1 2 2 3 3 Z") }
        #expect(throws: BodyMapPath.ParseError.wrongNumberCount) { try BodyMapPath(svg: "M0 Z") }
        let unknown = #"<svg viewBox="0 0 1 1"><path id="neck" d="M0 0 L1 1 Z"/></svg>"#
        #expect(throws: BodyMapFigure.LoadError.unknownRegion("neck")) { try BodyMapFigure(svg: Data(unknown.utf8)) }
    }

    /// FR-EX-1: the figure follows the profile until the toggle is used.
    @Test func figureDefaultsToTheProfile() {
        var options = BodyMapOptions()
        #expect(options.sex(profile: .female) == .female)
        #expect(options.sex(profile: .male) == .male)
        #expect(options.sex(profile: nil) == .male)
        options.chosenSex = .male
        #expect(options.sex(profile: .female) == .male)
    }

    // MARK: The list a tap shows

    private func summary(_ name: String, primary: [MuscleRegion], secondary: [MuscleRegion] = []) -> ExerciseSummary {
        ExerciseSummary(
            id: UUID(), name: name, type: .freeWeight, equipment: .barbell,
            primaryMuscles: primary, secondaryMuscles: secondary,
            isBuiltIn: false, isHidden: false, isUsed: false
        )
    }

    @Test func primaryMusclesComeFirst() {
        let bench = summary("Bench Press", primary: [.chest], secondary: [.triceps])
        let pushdown = summary("Pushdown", primary: [.triceps])
        let dip = summary("Dip", primary: [.triceps], secondary: [.chest])
        let squat = summary("Squat", primary: [.quads])
        let content = ExerciseLibrary.content(
            [bench, pushdown, squat, dip], query: ExerciseQuery(muscle: .triceps), recentIDs: []
        )
        #expect(content.all == [dip, pushdown, bench])
    }

    /// Recent is the top group, so with a muscle chosen it leaves secondary matches to the list.
    @Test func recentNeverPutsSecondaryBeforePrimary() {
        let bench = summary("Bench Press", primary: [.chest], secondary: [.triceps])
        let pushdown = summary("Pushdown", primary: [.triceps])
        let recentIDs = [bench.id, pushdown.id]
        let triceps = ExerciseLibrary.content([bench, pushdown], query: ExerciseQuery(muscle: .triceps), recentIDs: recentIDs)
        #expect(triceps.recent == [pushdown])
        #expect(triceps.all == [pushdown, bench])
        let everything = ExerciseLibrary.content([bench, pushdown], query: ExerciseQuery(), recentIDs: recentIDs)
        #expect(everything.recent == [bench, pushdown])
    }

    /// Every region leads to at least one built-in exercise.
    @Test func everyRegionHasExercises() throws {
        let catalog = try ExerciseCatalog.load()
        for muscle in MuscleRegion.allCases {
            #expect(catalog.contains { $0.primaryMuscles.contains(muscle) || $0.secondaryMuscles.contains(muscle) }, "\(muscle)")
        }
    }

    /// The map lists weight exercises, so a tap drops a Cardio filter but keeps the rest (FR-EX-7).
    @Test func tappingDropsOnlyACardioFilter() {
        var query = ExerciseQuery(equipment: .cable, type: .cardio)
        query.selectOnBodyMap(.lats)
        #expect(query == ExerciseQuery(equipment: .cable, muscle: .lats))

        query.type = .bodyweight
        query.selectOnBodyMap(nil)
        #expect(query == ExerciseQuery(equipment: .cable, type: .bodyweight))
    }
}
