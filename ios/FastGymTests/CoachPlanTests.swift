import XCTest
@testable import FastGym

@MainActor
final class CoachPlanTests: XCTestCase {
    private func exercise(_ id: String, _ name: String, type: String = "barbell", muscle: String = "Chest", percent: Double = 90) -> CatalogExercise {
        CatalogExercise(id: id, name: name, exerciseType: type, categories: [muscle], activations: [.init(muscleName: muscle, percent: percent)], isArchived: false)
    }

    private func block(_ json: String = #"{"id":"plan1","title":"Push","exercises":[{"exerciseName":"Bench Press","notes":"Pause","sets":[{"reps":8,"weightLb":135},{"reps":8,"weightLb":135},{"reps":6,"weightLb":155}]},{"exerciseName":"Lat Pulldown","sets":[{"reps":10,"weightLb":100}]}]}"#) -> CoachPlanBlock {
        try! JSONDecoder().decode(CoachPlanBlock.self, from: Data(json.utf8))
    }

    func testAlternativesShareTheMuscleAndSetKindAndSkipExercisesAlreadyPlanned() {
        let bench = exercise("bench", "Bench Press")
        let catalog = [
            bench,
            exercise("incline", "Incline Dumbbell Press", type: "dumbbell"),
            exercise("fly", "Cable Fly", type: "cable", percent: 70),
            exercise("row", "Barbell Row", muscle: "Back"),
            exercise("plank", "Chest Hold", type: "holds"),
            exercise("dips", "Dips", type: "calisthenics"),
        ]
        let options = CoachPlanEditing.alternatives(to: bench, sets: [.init(reps: 8)], excluding: ["dips"], catalog: catalog, recent: ["fly": 0])
        XCTAssertEqual(Set(options.map(\.id)), ["incline", "fly"])
        XCTAssertEqual(options.first?.id, "fly", "a recently used match ranks first")
        XCTAssertTrue(CoachPlanEditing.alternatives(to: nil, sets: [], excluding: [], catalog: catalog, recent: [:]).isEmpty)
    }

    func testSwapKeepsTheRepSchemeDropsLoadsAndTakesThemFromTheLatestSession() {
        let sets = block().exercises[0].sets
        let adapted = CoachPlanEditing.adapted(sets, to: "dumbbell")
        XCTAssertEqual(adapted.map(\.reps), [8, 8, 6])
        XCTAssertTrue(adapted.allSatisfy { $0.weightLb == nil && $0.notes == nil })
        XCTAssertEqual(CoachPlanEditing.adapted(sets, to: "holds").map(\.durationSeconds), [30, 30, 30])
        let weightedHold = CoachPlanEditing.adapted([.init(weightLb: 25, durationSeconds: 45)], to: "holds")
        XCTAssertEqual(weightedHold.first?.weightLb, 25)

        let old = HistorySession(date: Date(timeIntervalSince1970: 0), sets: [.init(kind: "strength", reps: 8, weight: 20)])
        let latest = HistorySession(date: Date(timeIntervalSince1970: 1_000), sets: [.init(kind: "strength", reps: 10, weight: 40), .init(kind: "strength", reps: 6, weight: 50)])
        XCTAssertEqual(CoachPlanEditing.fillingWeights(adapted, from: [old, latest]).map(\.weightLb), [50, 50, 50])
        XCTAssertEqual(CoachPlanEditing.fillingWeights(sets, from: [latest]), sets, "planned loads are never overwritten")
        XCTAssertEqual(CoachPlanEditing.fillingWeights(adapted, from: []), adapted)
    }

    func testIdenticalSetsAreGrouped() {
        let sets = block().exercises[0].sets.map(\.summarySet)
        let summary = SetSummary(sets, collapse: true, unit: .pounds, locale: Locale(identifier: "en"), ukrainian: false)
        XCTAssertEqual(summary.entries.count, 2)
        XCTAssertTrue(summary.text.hasPrefix("2 × 8 @ 135 lb"))
    }

    func testPlanStateSurvivesSavingAndFeedsImportAndCoachContext() throws {
        var state = CoachPlanState(block: block())
        XCTAssertFalse(state.isEdited)
        state.items[0].original = state.items[0].exercise
        state.items[0].exercise = .init(exerciseName: "Incline Dumbbell Press", notes: nil, sets: [.init(reps: 8)])
        state.items[0].exerciseId = "incline"
        state.items[1].status = .removed
        XCTAssertTrue(state.isEdited)
        XCTAssertEqual(state.pending, [0])

        let thread = CoachThread(id: "t", title: "T", messages: [CoachChatMessage(role: .user, content: "Plan")], updatedAt: Date(), planStates: [block().stateKey: state])
        let decoded = try JSONDecoder().decode(CoachThread.self, from: JSONEncoder().encode(thread))
        XCTAssertEqual(decoded.planStates?[block().stateKey], state)
        // Chats saved before plan edits existed still load.
        let legacy = try JSONDecoder().decode(CoachThread.self, from: Data(#"{"id":"t","title":"T","messages":[],"updatedAt":0}"#.utf8))
        XCTAssertNil(legacy.planStates)

        let plan = state.workoutPlan(id: "plan1", title: "Push", comments: nil, indices: state.pending)
        XCTAssertEqual(plan.exercises.map(\.exerciseId), ["incline"])
        XCTAssertTrue(state.summary.contains("planId plan1"))
        XCTAssertTrue(state.summary.contains("Incline Dumbbell Press"))
        XCTAssertFalse(state.summary.contains("Lat Pulldown"))
    }

    func testARevisedPlanGetsAFreshCardState() {
        let revised = block(#"{"id":"plan1","title":"Push","exercises":[{"exerciseName":"Incline Dumbbell Press","sets":[{"reps":8}]}]}"#)
        XCTAssertNotEqual(block().stateKey, revised.stateKey)
        XCTAssertTrue(block().isSaved)
        XCTAssertFalse(block(#"{"id":"demo_plan","title":"Demo","exercises":[]}"#).isSaved)
        XCTAssertFalse(block(#"{"title":"Preview","exercises":[]}"#).isSaved)
    }

    func testCardSwapsAnExerciseAndRemembersItAcrossRebuilds() {
        var saved: [String: CoachPlanState] = [:]
        var synced = 0
        let incline = exercise("incline", "Incline Dumbbell Press", type: "dumbbell")
        let actions = CoachCardActions(
            openSession: { _ in }, addableExercise: { _, _ in nil }, addExercise: { _ in false }, hasActiveWorkout: { false },
            importPlan: { _ in [] }, openWorkout: {},
            planState: { saved[$0] },
            savePlanState: { block, state, sync in saved[block.stateKey] = state; if sync { synced += 1 } }
        )
        let card = CoachSessionCardView(plan: block(), actions: actions)
        card.replace(0, with: incline)
        XCTAssertEqual(card.state.items[0].exercise.exerciseName, "Incline Dumbbell Press")
        XCTAssertEqual(card.state.items[0].original?.exerciseName, "Bench Press")
        XCTAssertEqual(card.state.items[0].exercise.sets.map(\.reps), [8, 8, 6])
        XCTAssertEqual(synced, 1)
        // A rebuilt card (unit change, reopened chat) shows the swap, not the original.
        XCTAssertEqual(CoachSessionCardView(plan: block(), actions: actions).state, card.state)
    }

    func testServerChartEventsBecomeProgressCards() {
        let event: [String: Any] = ["type": "ui", "chart": [
            "title": "Bench Press working weights", "metric": "Working weight", "unit": "lb", "chartType": "working-weights",
            "sessions": [
                ["label": "Oct 1, 26", "sets": [["weightLb": 95, "reps": 10, "kind": "warmup"], ["weightLb": 135, "reps": 8, "kind": "working"], ["weightLb": 145, "reps": 5, "kind": "working"]]],
                ["label": "Oct 8, 26", "sets": [["weightLb": 150, "reps": 5, "kind": "working"]]],
            ],
        ]]
        let block = CoachChartEvent.block(from: event)
        let parts = CoachInlineContent.parse("Trend is up." + (block ?? ""), isStreaming: false)
        guard case .card(.progressChart(let chart))? = parts.last else { return XCTFail("expected a chart card") }
        XCTAssertEqual(chart.points.map(\.value), [145, 150])
        XCTAssertEqual(chart.points.first?.detail, "5 reps · 2 sets")
        XCTAssertEqual(chart.title, "Bench Press working weights")
        XCTAssertNil(CoachChartEvent.block(from: ["type": "ui", "chart": ["title": "Empty", "points": []]]))
    }
}
