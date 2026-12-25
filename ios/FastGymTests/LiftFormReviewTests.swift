import CoreGraphics
import XCTest
@testable import FastGym

/// Coach review inputs: which stills go on the contact sheet, the measurements
/// sent with them, and the review saved with its check.
@MainActor
final class LiftFormReviewTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("LiftFormReviewTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testLiftDecisionSamplesTheFullRecordingAwayFromItsEndpoints() {
        XCTAssertEqual(FormLiftDecision.sampleTimes(duration: 60), [5, 15, 25, 35, 45, 55])
        XCTAssertTrue(FormLiftDecision.sampleTimes(duration: 0).isEmpty)
        XCTAssertTrue(FormLiftDecision.sampleTimes(duration: .nan).isEmpty)
    }

    func testLiftDecisionSamplesBottomAndTopOfRepsAfterSetup() {
        let reps = (1...5).map { number in
            LiftRep(number: number, startTime: Double(number) + 30,
                    bottomTime: Double(number) + 30.5, lockoutTime: Double(number) + 31,
                    bottomAngle: nil, depth: nil, feedback: [])
        }
        XCTAssertEqual(FormLiftDecision.sampleTimes(duration: 60, reps: reps), [31.5, 32, 33.5, 34, 35.5, 36])
    }

    private func frames(count: Int = 160) -> [PoseFrame] {
        (0..<count).map { index in
            let dip = 0.1 * sin(Double(index) / 6)
            return PoseFrame(time: Double(index) / 20, aspect: 9.0 / 16, joints: [
                .leftShoulder: CGPoint(x: 0.5, y: 0.30 + dip),
                .leftHip: CGPoint(x: 0.48, y: 0.55 + dip),
                .leftKnee: CGPoint(x: 0.55, y: 0.72),
                .leftAnkle: CGPoint(x: 0.5, y: 0.9),
            ])
        }
    }

    private func summary(reps count: Int = 5, cautionOnRep: Int? = 3) -> LiftFormSummary {
        let reps = (1...count).map { number in
            LiftRep(
                number: number, startTime: Double(number), bottomTime: Double(number) + 0.5, lockoutTime: Double(number) + 0.95,
                bottomAngle: 70, depth: 0.1,
                feedback: [
                    FormFeedback(check: .depth, level: .good, value: 0.1),
                    FormFeedback(check: .torsoLean, level: number == cautionOnRep ? .caution : .good, value: number == cautionOnRep ? 61 : 40),
                ]
            )
        }
        return LiftFormSummary(lift: .squat, view: .side, reps: reps)
    }

    // MARK: - Panels

    func testPanelsCoverFirstWorstAndLastRepAtEveryPhase() {
        let panels = FormReviewPanel.choose(lift: .squat, reps: summary().reps, frames: frames())
        XCTAssertEqual(Set(panels.map(\.rep)), [1, 3, 5])
        XCTAssertEqual(panels.count, 15)
        XCTAssertEqual(panels.map(\.number), Array(1...15), "numbered in order, as drawn")
        XCTAssertEqual(panels.prefix(5).map(\.phase), [.top, .descent, .bottom, .ascent, .lockout])
        XCTAssertEqual(panels.map(\.time), panels.map(\.time).sorted(), "in time order")
    }

    func testFewRepsDoNotRepeatPanels() {
        XCTAssertEqual(Set(FormReviewPanel.choose(lift: .squat, reps: summary(reps: 1, cautionOnRep: nil).reps, frames: frames()).map(\.rep)), [1])
        XCTAssertEqual(FormReviewPanel.choose(lift: .squat, reps: summary(reps: 2, cautionOnRep: nil).reps, frames: frames()).count, 10)
        XCTAssertTrue(FormReviewPanel.choose(lift: .squat, reps: [], frames: frames()).isEmpty)
    }

    func testMidAscentPanelUsesHalfTravelInsteadOfHalfTime() throws {
        let rep = LiftRep(number: 1, startTime: nil, bottomTime: 0, lockoutTime: 1,
                          bottomAngle: nil, depth: nil, feedback: [])
        let frames = [0.80, 0.78, 0.74, 0.60, 0.40].enumerated().map { index, y in
            PoseFrame(time: Double(index) / 4, aspect: 1, joints: [:],
                      movement: .init(lift: .bench, imagePoint: CGPoint(x: 0.5, y: y)))
        }
        let panels = FormReviewPanel.choose(lift: .bench, reps: [rep], frames: frames)
        XCTAssertEqual(panels.map(\.phase), [.bottom, .ascent, .lockout])
        XCTAssertEqual(try XCTUnwrap(panels.first { $0.phase == .ascent }).time, 0.75)
    }

    func testSparseTrackDoesNotDuplicateLandmarkFrames() {
        let rep = LiftRep(number: 1, startTime: 0, bottomTime: 0.4, lockoutTime: 0.8,
                          bottomAngle: nil, depth: nil, feedback: [])
        let frames = [0.0, 0.4, 0.8].map { PoseFrame(time: $0, aspect: 1, joints: [:]) }
        let panels = FormReviewPanel.choose(lift: .squat, reps: [rep], frames: frames)
        XCTAssertEqual(panels.map(\.phase), [.top, .bottom, .lockout])
        XCTAssertEqual(panels.map(\.number), [1, 2, 3])
    }

    // MARK: - Measurements

    func testMeasurementsNameChecksRepsAndPanels() throws {
        let summary = summary()
        let frames = frames()
        let panels = FormReviewPanel.choose(lift: .squat, reps: summary.reps, frames: frames)
        let json = FormReviewInput.json(summary: summary, frames: frames, panels: panels, exerciseName: "Barbell Squat", previous: [])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(object["lift"] as? String, "squat")
        XCTAssertEqual(object["cameraView"] as? String, "side")
        XCTAssertEqual(object["checks"] as? [String], ["depth", "torsoLean"])
        XCTAssertEqual((object["reps"] as? [[String: Any]])?.compactMap { $0["n"] as? Int }, [1, 2, 3, 4, 5])
        let sent = try XCTUnwrap(object["panels"] as? [[String: Any]])
        XCTAssertEqual(sent.compactMap { $0["panel"] as? Int }, Array(1...15))
        XCTAssertNotNil((sent[0]["angles"] as? [String: Double])?["knee"])
        XCTAssertLessThan(json.utf8.count, 60_000, "under the server's limit")
    }

    func testHashFollowsMeasurementsAndLanguage() {
        let json = FormReviewInput.json(summary: summary(), frames: frames(), panels: [], exerciseName: "Squat", previous: [])
        let changed = FormReviewInput.json(summary: summary(cautionOnRep: 2), frames: frames(), panels: [], exerciseName: "Squat", previous: [])
        XCTAssertEqual(FormReviewInput.hash(json, language: "en"), FormReviewInput.hash(json, language: "en"))
        XCTAssertNotEqual(FormReviewInput.hash(json, language: "en"), FormReviewInput.hash(changed, language: "en"))
        XCTAssertNotEqual(FormReviewInput.hash(json, language: "en"), FormReviewInput.hash(json, language: "uk"))
    }

    func testModelNameReadsWell() {
        XCTAssertEqual(FormReviewRequest.modelName("anthropic/claude-haiku-5.5"), "Claude Haiku 5.5")
        XCTAssertEqual(FormReviewRequest.modelName("google/gemini-3-flash:free"), "Gemini 3 Flash")
    }

    // MARK: - Saved with the check

    func testReviewIsSavedWithItsCheckAndDeletedWithIt() async throws {
        let history = LiftFormHistory(directory: directory)
        let record = try await history.save(.init(frames: frames(), summary: summary(), exercise: nil, source: .camera, aspect: 9.0 / 16))
        let review = StoredFormReview(
            review: FormReview(headline: "Chest drops on rep 3.", verdict: .minor, cues: [], visual: [], trend: nil, limits: [], confidence: .medium),
            model: "test/vision", promptVersion: 1, language: "en", inputHash: "abc",
            createdAt: Date(timeIntervalSince1970: 1_800_000_000), panelTimes: [1, 1.25]
        )
        history.saveReview(review, sheet: UIImage(systemName: "photo"), for: record.id)
        XCTAssertEqual(history.review(for: record.id), review)
        XCTAssertNotNil(history.reviewSheet(for: record.id))

        // A fresh store (the next launch) reads the same review.
        XCTAssertEqual(LiftFormHistory(directory: directory).review(for: record.id), review)

        history.delete(record.id)
        XCTAssertNil(history.review(for: record.id))
        // A review for a check that's gone isn't written.
        history.saveReview(review, sheet: nil, for: record.id)
        XCTAssertNil(history.review(for: record.id))
    }

    // MARK: - Contact sheet

    func testSheetLaysOutFiveColumnsOfNumberedStills() async throws {
        let summary = summary()
        let frames = frames()
        let panels = FormReviewPanel.choose(lift: .squat, reps: summary.reps, frames: frames)
        let stills = panels.map { FormReviewSheet.Still(panel: $0, pose: frames[$0.frameIndex], ghost: nil) }
        let rendered = await FormReviewSheet.render(stills, video: nil, aspect: 9.0 / 16)
        let sheet = try XCTUnwrap(rendered)
        XCTAssertTrue(sheet.photographedPanels.isEmpty, "skeleton panels have no video evidence")
        let image = sheet.image
        let size = FormReviewSheet.panelSize, gap = FormReviewSheet.gap
        XCTAssertEqual(image.size.width, 5 * size.width + 6 * gap)
        XCTAssertEqual(image.size.height, 3 * size.height + 4 * gap)
        XCTAssertLessThan(try XCTUnwrap(image.jpegData(compressionQuality: 0.72)).base64EncodedString().count, 3_000_000)
    }

    func testCropKeepsTheLifterAndPanelShape() {
        let crop = FormReviewSheet.crop(for: [frames()[0]], aspect: 9.0 / 16)
        XCTAssertEqual(crop.width / crop.height, FormReviewSheet.panelSize.width / FormReviewSheet.panelSize.height, accuracy: 0.001)
        // Hips at x 0.48 × aspect, knee at y 0.72: both inside.
        XCTAssertTrue(crop.contains(CGPoint(x: 0.48 * 9.0 / 16, y: 0.55)))
        XCTAssertTrue(crop.contains(CGPoint(x: 0.5 * 9.0 / 16, y: 0.9)))
    }
}
