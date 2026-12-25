import XCTest
@testable import FastGym

final class ExerciseSearchTests: XCTestCase {
    func testMuscleFilterLabelsFollowLanguageWithoutChangingFilterIdentity() throws {
        let previous = AppLanguage.current
        defer { AppLanguage.current = previous }
        AppLanguage.current = .ukrainian
        let scopes = FilterScope.scopes(for: .muscles, catalog: [], selectedTypes: [])
        XCTAssertEqual(scopes.first?.title, "Усі")
        let chest = try XCTUnwrap(scopes.first { $0.muscle == .chest })
        XCTAssertEqual(chest.title, "Груди")
        XCTAssertEqual(chest.id, "muscle-Chest")
        XCTAssertTrue(chest.matches(ExerciseQuery(muscleGroup: .chest)))
        AppLanguage.current = .english
        XCTAssertEqual(FilterScope.all.title, "All")
    }
    func testSearchUsesTranslatedAndOriginalNames() {
        let previous = AppLanguage.current
        defer { AppLanguage.current = previous }
        AppLanguage.current = .ukrainian
        let exercise = CatalogExercise(id: "bench", name: "Bench Press", exerciseType: "barbell", categories: [], activations: [], isArchived: false, ukrainian: .init(name: "Жим лежачи", description: "Опис"))
        XCTAssertEqual(exercise.displayName, "Жим лежачи")
        XCTAssertEqual(exercise.displayDescription, "Опис")
        XCTAssertEqual(ExerciseSearch.rank([exercise], query: ExerciseQuery(text: "жим")).map(\.id), ["bench"])
        XCTAssertEqual(ExerciseSearch.rank([exercise], query: ExerciseQuery(text: "bench")).map(\.id), ["bench"])
        AppLanguage.current = .english
        XCTAssertEqual(exercise.displayName, "Bench Press")
        XCTAssertNil(exercise.displayDescription)
    }
    private let bench = CatalogExercise(
        id: "bench",
        name: "Barbell Bench Press",
        exerciseType: "barbell",
        categories: ["Chest", "Shoulders", "Triceps"],
        activations: [
            .init(muscleName: "Lower Chest", percent: 100),
            .init(muscleName: "Upper Chest", percent: 85),
            .init(muscleName: "Triceps", percent: 55),
        ],
        isArchived: false
    )
    private let incline = CatalogExercise(
        id: "incline",
        name: "Incline Barbell Bench Press",
        exerciseType: "barbell",
        categories: ["Chest"],
        activations: [.init(muscleName: "Upper Chest", percent: 85)],
        isArchived: false
    )
    private let dumbbell = CatalogExercise(
        id: "db",
        name: "Dumbbell Bench Press",
        exerciseType: "dumbbell",
        categories: ["Chest"],
        activations: [.init(muscleName: "Lower Chest", percent: 80)],
        isArchived: false
    )
    private let squat = CatalogExercise(
        id: "squat",
        name: "Barbell Back Squat",
        exerciseType: "barbell",
        categories: ["Upper Legs"],
        activations: [.init(muscleName: "Quadriceps", percent: 100)],
        isArchived: false
    )

    func testShortTyposFindDipsEvenWithAnotherMuscleSelected() {
        let dips = CatalogExercise(id: "dips", name: "Dips", exerciseType: "calisthenics", categories: ["Triceps"], activations: [], isArchived: false)
        for text in ["dis", "dps", "dpis", "dipp", "dils"] {
            let query = ExerciseQuery(text: text, muscleGroup: .chest)
            XCTAssertEqual(ExerciseSearch.rank([bench, dips], query: query).map(\.id), ["dips"], text)
            let ranges = ExerciseSearch.highlightRanges(in: dips.name, query: text)
            XCTAssertEqual(ranges.map { String(dips.name[$0]) }, ["Dips"], text)
        }
    }

    func testShortFuzzySearchKeepsExactPrefixesAheadAndAvoidsUnrelatedNoise() {
        let dips = CatalogExercise(id: "dips", name: "Dips", exerciseType: "calisthenics", categories: [], activations: [], isArchived: false)
        let discus = CatalogExercise(id: "discus", name: "Discus Throw", exerciseType: "activity", categories: [], activations: [], isArchived: false)
        XCTAssertEqual(ExerciseSearch.rank([dips, discus], query: ExerciseQuery(text: "dis")).map(\.id), ["discus", "dips"])
        XCTAssertTrue(ExerciseSearch.rank([dips, bench], query: ExerciseQuery(text: "xyq")).isEmpty)
        XCTAssertTrue(ExerciseSearch.rank([dips], query: ExerciseQuery(text: "ds")).isEmpty, "Two-letter searches should not fuzzy-match everything")
    }

    func testEquipmentAndMuscleQueryPrefersTheShorterBench() {
        let results = ExerciseSearch.rank([incline, dumbbell, squat, bench], query: ExerciseQuery(text: "bb bench"))
        XCTAssertEqual(results.map(\.id), ["bench", "incline"])
    }

    func testPecsMatchesChestAndRanksHigherActivationFirstWhenNamesTie() {
        let results = ExerciseSearch.rank([squat, dumbbell, bench], query: ExerciseQuery(text: "pecs", sort: .activation))
        XCTAssertEqual(results.first?.id, "bench")
        XCTAssertFalse(results.contains { $0.id == "squat" })
    }

    func testTypoStillFindsBench() {
        let results = ExerciseSearch.rank([squat, bench], query: ExerciseQuery(text: "benc"))
        XCTAssertEqual(results.first?.id, "bench")
    }

    func testRecentSortPutsDoneExercisesFirstAndKeepsTheRest() {
        let query = ExerciseQuery(recent: ["squat": 0])
        let recent = ExerciseSearch.rank([bench, squat], query: query)
        XCTAssertEqual(recent.map(\.id), ["squat", "bench"])

        var searching = query
        searching.text = "bench"
        let found = ExerciseSearch.rank([bench, squat], query: searching)
        XCTAssertEqual(found.map(\.id), ["bench"])
    }

    func testCategoryAndEquipmentFiltersAreCombined() {
        var query = ExerciseQuery()
        query.equipment = ["barbell"]
        query.categories = ["Chest"]
        let results = ExerciseSearch.rank([bench, dumbbell, squat], query: query)
        XCTAssertEqual(Set(results.map(\.id)), ["bench"])
    }

    func testMusclePillMatchesTheExercisesMuscleGroupAndKeepsSearch() {
        var query = ExerciseQuery()
        query.muscleGroup = .chest
        // Bench also lists Triceps, but its strongest muscle puts it under Chest.
        XCTAssertEqual(Set(ExerciseSearch.rank([bench, dumbbell, squat], query: query).map(\.id)), ["bench", "db"])

        query.muscleGroup = .triceps
        XCTAssertTrue(ExerciseSearch.rank([bench, dumbbell, squat], query: query).isEmpty)

        query.muscleGroup = .chest
        query.text = "dumbbell"
        XCTAssertEqual(ExerciseSearch.rank([bench, dumbbell, squat], query: query).map(\.id), ["db"])
    }

    func testSearchUsesEquipmentAsPriorityWithoutHidingOtherMatches() {
        let query = ExerciseQuery(text: "bench", equipment: ["barbell"])
        let ids = ExerciseSearch.rank([dumbbell, bench, incline, squat], query: query).map(\.id)
        XCTAssertEqual(Set(ids), ["bench", "incline", "db"])
        XCTAssertEqual(ids.last, "db")
    }

    func testSearchKeepsOtherMusclesAndPrioritizesSelectedMuscle() {
        let shoulder = CatalogExercise(id: "shoulder", name: "Shoulder Press", exerciseType: "dumbbell", categories: ["Shoulders"], activations: [], isArchived: false)
        var query = ExerciseQuery(text: "press", muscleGroup: .shoulders)
        XCTAssertEqual(ExerciseSearch.rank([bench, shoulder], query: query).map(\.id), ["shoulder", "bench"])
        query.muscleGroup = .triceps
        XCTAssertEqual(Set(ExerciseSearch.rank([bench, shoulder], query: query).map(\.id)), ["bench", "shoulder"], "No matching exercise under the selected tab must not hide other search matches")
        query.text = ""
        XCTAssertTrue(ExerciseSearch.rank([bench, shoulder], query: query).isEmpty, "Browsing without text still filters strictly")
    }

    private let facePull = CatalogExercise(
        id: "face",
        name: "Face Pull",
        exerciseType: "cable",
        categories: ["Shoulders", "Back"],
        activations: [.init(muscleName: "Rear Delts", percent: 90), .init(muscleName: "Traps", percent: 50)],
        isArchived: false
    )
    private let row = CatalogExercise(
        id: "row",
        name: "Seated Cable Row",
        exerciseType: "cable",
        categories: ["Back"],
        activations: [.init(muscleName: "Lats", percent: 90), .init(muscleName: "Rear Delts", percent: 30)],
        isArchived: false
    )
    private let rearFly = CatalogExercise(
        id: "fly",
        name: "Rear Delt Fly",
        exerciseType: "dumbbell",
        categories: ["Shoulders"],
        activations: [.init(muscleName: "Rear Delts", percent: 60)],
        isArchived: false
    )
    private let lateral = CatalogExercise(
        id: "lateral",
        name: "Lateral Raise",
        exerciseType: "dumbbell",
        categories: ["Shoulders"],
        activations: [.init(muscleName: "Side Delts", percent: 100)],
        isArchived: false
    )

    func testMuscleSearchUsesActivationAndPutsNameMatchesFirst() {
        let results = ExerciseSearch.rank([row, lateral, facePull, rearFly], query: ExerciseQuery(text: "rear delts"))
        XCTAssertEqual(results.map(\.id), ["fly", "face", "row"])
    }

    func testNameMatchBeatsARecentMuscleMatch() {
        let query = ExerciseQuery(text: "rear delts", recent: ["face": 0])
        XCTAssertEqual(ExerciseSearch.rank([facePull, rearFly], query: query).first?.id, "fly")
    }

    func testMuscleAndEquipmentTyposStillMatch() {
        let delts = ExerciseSearch.rank([row, lateral, facePull], query: ExerciseQuery(text: "reer delts"))
        XCTAssertEqual(delts.first?.id, "face")
        XCTAssertFalse(delts.contains { $0.id == "lateral" })

        let posterior = ExerciseSearch.rank([lateral, facePull], query: ExerciseQuery(text: "posterior deltoid"))
        XCTAssertEqual(posterior.map(\.id), ["face"])

        let dumbbells = ExerciseSearch.rank([facePull, lateral, rearFly], query: ExerciseQuery(text: "dumbells"))
        XCTAssertEqual(Set(dumbbells.map(\.id)), ["lateral", "fly"])
    }

    func testSwappedLettersStillFindTheName() {
        XCTAssertEqual(ExerciseSearch.rank([squat, bench], query: ExerciseQuery(text: "bnech")).first?.id, "bench")
    }

    func testHighlightCoversTheMatchedWords() {
        let name = "Rear Delt Fly"
        let parts = ExerciseSearch.highlightRanges(in: name, query: "rear delts").map { String(name[$0]) }
        XCTAssertEqual(parts, ["Rear", "Delt"])
        let typo = ExerciseSearch.highlightRanges(in: name, query: "reer delts").map { String(name[$0]) }
        XCTAssertEqual(typo, ["Rear", "Delt"])
        let chest = "Chest Supported Barbell Row"
        XCTAssertEqual(ExerciseSearch.highlightRanges(in: chest, query: "chest").map { String(chest[$0]) }, ["Chest"])
    }

    func testAHitInsideAWordIsNotANameMatch() {
        let forearm = CatalogExercise(
            id: "forearm",
            name: "Forearm Barbell Curl",
            exerciseType: "barbell",
            categories: ["Forearms"],
            activations: [.init(muscleName: "Forearms", percent: 100), .init(muscleName: "Rear Delts", percent: 5)],
            isArchived: false
        )
        let results = ExerciseSearch.rank([forearm, facePull], query: ExerciseQuery(text: "rear delts"))
        XCTAssertEqual(results.map(\.id), ["face", "forearm"])
        XCTAssertTrue(ExerciseSearch.highlightRanges(in: forearm.name, query: "rear").isEmpty)
    }

    func testRecencyDoesNotLiftAWeakMuscleMatch() {
        let query = ExerciseQuery(text: "rear delts", recent: ["row": 0])
        XCTAssertEqual(ExerciseSearch.rank([row, facePull], query: query).map(\.id), ["face", "row"])
    }

    func testTyposAndMissingSpacesFindAndHighlightTheName() {
        let flat = CatalogExercise(
            id: "flat", name: "Bench Press", exerciseType: "barbell", categories: ["Chest"],
            activations: [.init(muscleName: "Lower Chest", percent: 100)], isArchived: false
        )
        for text in ["benct press", "benchpress", "bnech press", "benchprss"] {
            XCTAssertEqual(ExerciseSearch.rank([squat, flat], query: ExerciseQuery(text: text)).map(\.id), ["flat"], text)
            let parts = ExerciseSearch.highlightRanges(in: flat.name, query: text).map { String(flat.name[$0]) }
            XCTAssertEqual(parts, ["Bench", "Press"], text)
        }
        let partial = ExerciseSearch.highlightRanges(in: "Barbell Bench Press", query: "benchpr")
            .map { String("Barbell Bench Press"[$0]) }
        XCTAssertEqual(partial, ["Bench", "Pr"])
    }
}
