import XCTest
@testable import FastGym

final class MuscleGroupTests: XCTestCase {
    private func exercise(
        _ name: String,
        muscles: [(String, Double)] = [],
        categories: [String] = []
    ) -> CatalogExercise {
        CatalogExercise(
            id: name,
            name: name,
            exerciseType: "general",
            categories: categories,
            activations: muscles.map { .init(muscleName: $0.0, percent: $0.1) },
            isArchived: false
        )
    }

    func testNeckResolvesToItsOwnRegionAndBackGroup() {
        XCTAssertEqual(WeeklyProgress.regionIDs(for: "Neck"), [18])
        XCTAssertEqual(MuscleGroup.of(exercise("Neck Curl", muscles: [("Neck", 90)])), .back)
    }

    func testStrongestMuscleDecidesTheGroup() {
        let bench = exercise("Bench Press", muscles: [("Triceps", 55), ("Lower Chest", 100)])
        XCTAssertEqual(MuscleGroup.of(bench), .chest)
        let raise = exercise("Lateral Dumbbell Raise", muscles: [("Side Delts", 90), ("Traps", 30)])
        XCTAssertEqual(MuscleGroup.of(raise), .shoulders)
    }

    func testFallsBackToCategoryThenName() {
        XCTAssertEqual(MuscleGroup.of(exercise("Mystery", categories: ["Calves"])), .calves)
        XCTAssertEqual(MuscleGroup.of(exercise("Tricep Pushdown")), .triceps)
        XCTAssertEqual(MuscleGroup.of(exercise("Bouldering")), .other)
    }

    func testGroupsKeepRankOrderAndPutOtherLast() {
        let ranked = [
            exercise("Bouldering"),
            exercise("Calf Press", muscles: [("Calves", 100)]),
            exercise("Preacher Curl", muscles: [("Biceps", 95)]),
            exercise("Seated Calf Raise", muscles: [("Calves", 100)]),
        ]
        let groups = MuscleGroup.group(ranked)
        XCTAssertEqual(groups.map(\.group), [.calves, .biceps, .other])
        XCTAssertEqual(groups[0].exercises.map(\.name), ["Calf Press", "Seated Calf Raise"])
    }

    func testAddedExercisesMoveToTheEndOfTheirRow() {
        let ranked = [
            exercise("Lateral Raise", muscles: [("Side Delts", 90)]),
            exercise("Cable Lateral Raise", muscles: [("Side Delts", 95)]),
            exercise("Overhead Press", muscles: [("Front Delts", 90)]),
            exercise("Rear Delt Fly", muscles: [("Rear Delts", 80)]),
        ]
        let added: Set<String> = ["Lateral Raise", "Overhead Press"]
        let groups = MuscleGroup.group(ranked) { added.contains($0.name) }
        XCTAssertEqual(
            groups[0].exercises.map(\.name),
            ["Cable Lateral Raise", "Rear Delt Fly", "Lateral Raise", "Overhead Press"]
        )
    }
}

final class EquipmentTypesTests: XCTestCase {
    private func exercise(_ id: String, type: String, archived: Bool = false) -> CatalogExercise {
        CatalogExercise(id: id, name: id, exerciseType: type, categories: [], activations: [], isArchived: archived)
    }

    func testChipsComeFromCatalogTypesInUsualOrder() {
        let catalog = [
            exercise("a", type: "cable"),
            exercise("b", type: "barbell"),
            exercise("c", type: "smith", archived: true),
            exercise("d", type: "kettlebell"),
        ]
        XCTAssertEqual(Equipment.types(in: catalog), ["barbell", "cable", "kettlebell"])
        XCTAssertEqual(Equipment.title(for: "kettlebell"), "Kettlebell")
    }

    func testSelectedTypeStaysEvenIfMissing() {
        XCTAssertEqual(Equipment.types(in: [exercise("a", type: "cable")], keeping: ["dumbbell"]), ["dumbbell", "cable"])
    }
}
