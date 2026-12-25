import Foundation

@main
struct PlannedWorkoutSessionRegression {
    static func main() {
        testButtonTitles()
        testNewExerciseIsAppended()
        testExistingExerciseIsNotDuplicated()
        testIdenticalReapplyIsANoOp()
        testLoggedSetConsumesOneDuplicate()
        testDuplicatePlanRowsCombine()
        testNumericFormattingMatches()
        testUnknownAndCaseInsensitiveNames()
        testEmptyStrengthExerciseIsStillAdded()
        testSourceInvariants()
        print("PASS: planned workout import queues suggestions without duplicating exercises")
    }

    private static func testButtonTitles() {
        expect(
            PlannedWorkoutSessionMerge.buttonTitle(hasActiveUnfinishedWorkout: true) == "Add to current session",
            "Active session button title"
        )
        expect(
            PlannedWorkoutSessionMerge.buttonTitle(hasActiveUnfinishedWorkout: false) == "Start a session with these exercises",
            "No-session button title"
        )
    }

    private static func testNewExerciseIsAppended() {
        let result = PlannedWorkoutSessionMerge.changes(
            plan: [plan("Bench Press", sets: [("8", "135"), ("6", "145")])],
            catalog: [("bench", "Bench Press")],
            session: []
        )
        expect(result.matchedExerciseIDs == ["bench"], "New exercise is recognized")
        expect(result.changes.count == 1, "New exercise produces one add")
        guard case .addExercise(let exerciseID, let suggestions) = result.changes.first else {
            fail("Expected an added exercise")
            return
        }
        expect(exerciseID == "bench", "Added the catalog id")
        expect(suggestions == [set("8", "135"), set("6", "145")], "Queued every planned set")
    }

    private static func testExistingExerciseIsNotDuplicated() {
        let session = [
            PlannedSessionExerciseSnapshot(
                exerciseID: "bench",
                loggedSets: [set("10", "95")],
                suggestions: []
            )
        ]
        let result = PlannedWorkoutSessionMerge.changes(
            plan: [plan("Bench Press", sets: [("8", "135")])],
            catalog: [("bench", "Bench Press")],
            session: session
        )
        expect(result.changes.count == 1, "Existing exercise is updated once")
        guard case .updateSuggestions(let exerciseID, let suggestions) = result.changes.first else {
            fail("Expected suggestion update rather than a second exercise")
            return
        }
        expect(exerciseID == "bench", "Updated the exercise already in the session")
        expect(suggestions == [set("8", "135")], "Logged set stayed logged and the plan was queued")
    }

    private static func testIdenticalReapplyIsANoOp() {
        let queued = [set("8", "135"), set("6", "145")]
        let result = PlannedWorkoutSessionMerge.changes(
            plan: [plan("Bench Press", sets: [("8", "135"), ("6", "145")])],
            catalog: [("bench", "Bench Press")],
            session: [
                PlannedSessionExerciseSnapshot(
                    exerciseID: "bench",
                    loggedSets: [],
                    suggestions: queued
                )
            ]
        )
        expect(result.changes.isEmpty, "Reapplying the same plan does not queue another copy")
        expect(result.matchedExerciseIDs == ["bench"], "A fully represented plan still counts as applied")
    }

    private static func testLoggedSetConsumesOneDuplicate() {
        let merged = PlannedWorkoutSessionMerge.mergedSuggestions(
            logged: [set("8", "100"), set("8", "100")],
            existing: [set("8", "100")],
            incoming: [set("8", "100"), set("8", "100"), set("8", "100")]
        )
        expect(merged == [set("8", "100")], "One logged set and one queued set leave one of three identical planned sets")
    }

    private static func testDuplicatePlanRowsCombine() {
        let result = PlannedWorkoutSessionMerge.changes(
            plan: [
                plan("Bench Press", sets: [("8", "135")]),
                plan("bench press", sets: [("5", "155")])
            ],
            catalog: [("bench", "Bench Press")],
            session: []
        )
        expect(result.changes.count == 2, "The second plan row updates the exercise added by the first")
        guard case .addExercise(_, let first) = result.changes[0],
              case .updateSuggestions(_, let second) = result.changes[1] else {
            fail("Duplicate plan rows should add once, then update")
            return
        }
        expect(first == [set("8", "135")], "First row queued its set")
        expect(second == [set("8", "135"), set("5", "155")], "Second row appended instead of creating another exercise")
        expect(result.matchedExerciseIDs == ["bench"], "The catalog exercise is matched once")
    }

    private static func testNumericFormattingMatches() {
        expect(set("8", "135").matches(set("8", "135.0")), "135 and 135.0 are the same suggestion")
        expect(!set("8", "135").matches(set("8", "145")), "Different weights stay distinct")
        expect(!set("", "135").matches(set("135", "")), "A weight-only set does not match a reps-only set")
        let merged = PlannedWorkoutSessionMerge.mergedSuggestions(
            logged: [set("8", "135")],
            existing: [],
            incoming: [set("8", "135.0")]
        )
        expect(merged.isEmpty, "A logged 135 set consumes a planned 135.0 set")
    }

    private static func testUnknownAndCaseInsensitiveNames() {
        let result = PlannedWorkoutSessionMerge.changes(
            plan: [
                plan("Not In Catalog", sets: [("10", "50")]),
                plan("  ", sets: [("10", "50")]),
                plan("squat", sets: [("5", "225")])
            ],
            catalog: [("squat", "Squat"), ("bench", "Bench Press")],
            session: []
        )
        expect(result.matchedExerciseIDs == ["squat"], "Unknown names are skipped")
        guard case .addExercise(let exerciseID, let suggestions) = result.changes.first else {
            fail("Expected the recognized exercise")
            return
        }
        expect(exerciseID == "squat" && suggestions == [set("5", "225")], "Case-insensitive catalog match")
    }

    private static func testEmptyStrengthExerciseIsStillAdded() {
        let result = PlannedWorkoutSessionMerge.changes(
            plan: [PlannedWorkoutPlanExercise(name: "Run", sets: [])],
            catalog: [("run", "Run")],
            session: []
        )
        expect(result.matchedExerciseIDs == ["run"], "An exercise with no strength sets is still part of the plan")
        guard case .addExercise(_, let suggestions) = result.changes.first else {
            fail("Expected the empty-strength exercise to be added")
            return
        }
        expect(suggestions.isEmpty, "Timed-only plans do not invent weight suggestions")
    }

    private static func testSourceInvariants() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let actions = read("ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainerActions.swift", root: root)
        let container = read("ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift", root: root)
        let models = read("ios-legacy/SGym/Other/Workout/WorkoutModels.swift", root: root)
        let chat = read("ios-legacy/SGym/Other/App/Views/CoachChatView.swift", root: root)
        let home = read("ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift", root: root)
        let homeView = read("ios-legacy/SGym/Other/App/Views/AuthenticatedHomeView.swift", root: root)
        let sessionView = read("ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift", root: root)

        let accept = functionBody("acceptSuggestion", in: actions)
        let commit = functionBody("commitSuggestionAccept", in: actions)
        let reject = functionBody("rejectSuggestion", in: actions)
        let plannedReject = functionBody("rejectPlannedSuggestion", in: actions)
        expect(accept.contains("storage.suggestedSet.id"), "Single-set accept still uses the historical suggestion id")
        expect(
            commit.contains("storage.suggestedSet.id == acceptedSet.id"),
            "Single-set accept still refuses a different suggestion id"
        )
        expect(commit.contains("updatedStorage.isSuggestionVisible = false"), "Accepting the historical suggestion still clears that one slot")
        expect(reject.contains("updatedStorage.areSuggestionsEnabled = false"), "Rejecting the historical suggestion still disables future suggestions")
        expect(plannedReject.contains("suppressContextualSuggestionsForPlan()"), "Rejecting a planned set keeps contextual suggestions disabled")
        expect(
            container.contains("guard !updatedStorage.historicalSets.isEmpty else"),
            "Empty history still suppresses the positional suggestion"
        )
        expect(
            container.contains("storage.plannedSuggestions"),
            "Planned sets render from the same storage as the historical suggestion"
        )
        expect(models.contains("decodeIfPresent([WorkoutSet].self, forKey: .plannedSuggestions)"), "Older drafts omit planned suggestions")
        expect(chat.contains("PlannedWorkoutSessionMerge.buttonTitle"), "The planned-workout card uses the shared button titles")
        expect(chat.contains("func addPlannedSet") == false, "Chat does not log plan sets itself")
        expect(home.contains("func addPlannedSet("), "Single Approve still logs one set immediately")
        expect(home.contains("PlannedWorkoutSessionMerge.changes("), "Import goes through the shared merge")
        expect(home.contains("hasFreshActiveSession && !isEditingCompletedSession"), "Editing a finished workout is not an active session")
        expect(homeView.contains("onAddPlannedWorkout:"), "Home coach can import a plan")
        expect(homeView.contains("openStartedSession()"), "A plan with no live session starts one")
        expect(sessionView.contains("applyImportedPlannedWorkout"), "An open session receives the imported suggestions")
    }

    private static func plan(_ name: String, sets: [(String, String)]) -> PlannedWorkoutPlanExercise {
        PlannedWorkoutPlanExercise(name: name, sets: sets.map { set($0.0, $0.1) })
    }

    private static func set(_ reps: String, _ weight: String) -> PlannedSetMetrics {
        PlannedSetMetrics(reps: reps, weight: weight)
    }

    private static func read(_ path: String, root: URL) -> String {
        let url = root.appendingPathComponent(path)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            fail("Could not read \(path)")
            return ""
        }
        return text
    }

    private static func functionBody(_ name: String, in source: String) -> String {
        guard let start = source.range(of: "func \(name)") else {
            fail("Missing \(name)")
            return ""
        }
        let rest = source[start.upperBound...]
        guard let next = rest.range(of: "\n    func ") else {
            return String(rest)
        }
        return String(rest[..<next.lowerBound])
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else {
            fail(message)
            return
        }
    }

    private static func fail(_ message: String) {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}
