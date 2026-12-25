import XCTest
@testable import FastGym

@MainActor
final class LiftPercentileTests: XCTestCase {
    func testOnlyEquivalentExerciseVariantsAreMatched() {
        XCTAssertEqual(LiftPercentile(name: " Barbell   Flat Bench Press ", equipment: "barbell"), .bench)
        XCTAssertEqual(LiftPercentile(name: "Weighted Pull-Up", equipment: "calisthenics"), .pullUp)
        XCTAssertEqual(LiftPercentile(name: "Front Squat", equipment: "barbell"), .frontSquat)
        XCTAssertNil(LiftPercentile(name: "Bench Press", equipment: "smith"))
        XCTAssertNil(LiftPercentile(name: "Romanian Deadlift", equipment: "barbell"))
        XCTAssertNil(LiftPercentile(name: "Assisted Pull-Up", equipment: "calisthenics"))
        XCTAssertTrue(LiftPercentile.bench.hasCompetition)
        XCTAssertFalse(LiftPercentile.frontSquat.hasCompetition)
    }

    func testEstimateUsesTheCorrectLoadAndSkipsHighRepsAndTimedSets() throws {
        let history = [HistorySession(date: .now, sets: [
            HistorySet(kind: "strength", reps: 5, weight: 20),
            HistorySet(kind: "strength", reps: 11, weight: 200),
            HistorySet(kind: "holds", reps: 8, weight: 200),
            HistorySet(kind: "strength", reps: 9, weight: 0),
        ])]
        let barbell = try XCTUnwrap(LiftPercentile.bench.latestEstimate(history, bodyWeightLb: 160)?.pounds)
        let pullUp = try XCTUnwrap(LiftPercentile.pullUp.latestEstimate(history, bodyWeightLb: 160)?.pounds)
        XCTAssertEqual(barbell, 20 * (1 + 5.0 / 30), accuracy: 0.0001)
        XCTAssertEqual(pullUp, 210, accuracy: 0.0001)
        XCTAssertNil(LiftPercentile.pullUp.latestEstimate(history, bodyWeightLb: nil))

        let unweighted = [HistorySession(date: .now, sets: [HistorySet(kind: "strength", reps: 1, weight: 0)])]
        XCTAssertEqual(LiftPercentile.pullUp.latestEstimate(unweighted, bodyWeightLb: 160)?.pounds, 160)
    }

    func testLatestEstimateUsesNewestEligibleWorkoutAndReplacesOnlyOlderOverrides() throws {
        let older = Date(timeIntervalSince1970: 100)
        let recent = Date(timeIntervalSince1970: 200)
        let history = [
            HistorySession(date: older, sets: [HistorySet(kind: "strength", reps: 1, weight: 300)]),
            HistorySession(date: recent, sets: [
                HistorySet(kind: "strength", reps: 3, weight: 200),
                HistorySet(kind: "strength", reps: 2, weight: 190),
            ]),
            HistorySession(date: Date(timeIntervalSince1970: 300), sets: [HistorySet(kind: "strength", reps: 12, weight: 215)]),
        ]
        let estimate = try XCTUnwrap(LiftPercentile.squat.latestEstimate(history, bodyWeightLb: nil))
        XCTAssertEqual(estimate.workoutDate, recent)
        XCTAssertEqual(estimate.pounds, 220, accuracy: 0.0001)
        XCTAssertTrue(LiftPercentilePreferences.ManualMax(pounds: 300, workoutDate: older).superseded(by: estimate))
        XCTAssertFalse(LiftPercentilePreferences.ManualMax(pounds: 300, workoutDate: recent).superseded(by: estimate))
    }

    func testSavedInputsAndResultStayWithTheirAccountAndExercise() throws {
        let suite = "LiftPercentileTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let input = LiftPercentile.Input(sex: .female, bodyWeight: 68, maxWeight: 90, unit: .kilograms, population: .gym, age: 27)
        let result = LiftPercentile.Result(percentile: 71, sampleSize: 530, population: "self_reported_gym")
        var saved = LiftPercentilePreferences(sex: .female, age: 27, bodyWeightLb: WeightUnit.kilograms.pounds(fromDisplayed: 68))
        saved.exercises["squat"] = .init(manualMax: .init(pounds: 200, workoutDate: nil), comparison: .init(input: input, result: result))
        saved.exercises["deadlift"] = .init(population: .competition)
        saved.save(account: "user:one", defaults: defaults)

        XCTAssertEqual(LiftPercentilePreferences.load(account: "user:one", defaults: defaults), saved)
        XCTAssertEqual(LiftPercentilePreferences.load(account: "user:two", defaults: defaults), .init())
        XCTAssertEqual(LiftPercentilePreferences.load(account: "test:user:one", defaults: defaults), .init())
        XCTAssertEqual(LiftPercentilePreferences.load(account: nil, defaults: defaults), .init())
        LiftPercentilePreferences.remove(account: "user:one", defaults: defaults)
        XCTAssertEqual(LiftPercentilePreferences.load(account: "user:one", defaults: defaults), .init())
    }

    func testAutomaticInputNeedsSexBodyWeightAndAMax() throws {
        let history = [HistorySession(date: .now, sets: [HistorySet(kind: "strength", reps: 5, weight: 225)])]
        let profile = LiftPercentileProfile(sex: .male, bodyWeightLb: 180)
        let input = try XCTUnwrap(LiftPercentile.squat.automaticInput(
            unit: .pounds, saved: .init(age: 30), exerciseID: "squat", profile: profile, history: history
        ))
        XCTAssertEqual(input.sex, .male)
        XCTAssertEqual(input.bodyWeight, 180)
        XCTAssertEqual(input.maxWeight, 262.5, accuracy: 0.0001)
        XCTAssertEqual(input.population, .gym)
        XCTAssertEqual(input.age, 30)

        XCTAssertNil(LiftPercentile.squat.automaticInput(
            unit: .pounds, saved: .init(), exerciseID: "squat", profile: .init(bodyWeightLb: 180), history: history))
        XCTAssertNil(LiftPercentile.squat.automaticInput(
            unit: .pounds, saved: .init(), exerciseID: "squat", profile: .init(sex: .male), history: history))
        XCTAssertNil(LiftPercentile.squat.automaticInput(
            unit: .pounds, saved: .init(), exerciseID: "squat", profile: profile, history: []))

        // A max typed in the sheet, and its population choice, carry over.
        var saved = LiftPercentilePreferences(sex: .female)
        saved.exercises["squat"] = .init(population: .competition, manualMax: .init(pounds: 300, workoutDate: .now))
        let typed = try XCTUnwrap(LiftPercentile.squat.automaticInput(
            unit: .pounds, saved: saved, exerciseID: "squat", profile: profile, history: history
        ))
        XCTAssertEqual(typed.sex, .female)
        XCTAssertEqual(typed.maxWeight, 300)
        XCTAssertEqual(typed.population, .competition)
        XCTAssertNil(typed.age)
    }

    func testProfilePrefillReadsOnlyKnownSexAndPositiveWeight() {
        XCTAssertEqual(LiftPercentileProfile(gender: "female", latestWeightLb: 150.5), .init(sex: .female, bodyWeightLb: 150.5))
        XCTAssertEqual(LiftPercentileProfile(gender: " Male ", latestWeightLb: nil), .init(sex: .male, bodyWeightLb: nil))
        XCTAssertEqual(LiftPercentileProfile(gender: nil, latestWeightLb: 0), .init())
        XCTAssertEqual(LiftPercentileProfile(gender: "other", latestWeightLb: Double.nan), .init())
    }

    func testSexChosenInTheSheetBeatsTheProfile() {
        let profile = LiftPercentileProfile(sex: .female, bodyWeightLb: 150)
        XCTAssertEqual(LiftPercentilePreferences().prefilledSex(from: profile), .female)
        XCTAssertEqual(LiftPercentilePreferences(sex: .male).prefilledSex(from: profile), .male)
        XCTAssertNil(LiftPercentilePreferences().prefilledSex(from: .init()))
    }

    func testAgeFilterRejectsProviderFallbackAndKeepsCohortsSeparate() throws {
        let baseline = try decode(gymCount: 3330)
        let ageGroup = try decode(gymCount: 460)
        XCTAssertEqual(ageGroup.result(for: .gym, allAges: baseline)?.sampleSize, 460)
        XCTAssertNil(baseline.result(for: .gym, allAges: baseline))
        XCTAssertEqual(baseline.result(for: .gym)?.percentile, 70)
        XCTAssertEqual(ageGroup.result(for: .competition)?.percentile, 45)
        XCTAssertNil(try decode(gymCount: 0).result(for: .gym))
    }

    private func decode(gymCount: Int) throws -> LiftPercentile.Response {
        let data = Data("""
        {"success":true,
         "gym":{"percentile":70,"sample_size":\(gymCount),"population":"self_reported_gym"},
         "verified":{"percentile":45,"sample_size":2415,"population":"verified_competition"}}
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(LiftPercentile.Response.self, from: data)
    }
}
