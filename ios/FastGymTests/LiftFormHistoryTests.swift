import CoreGraphics
import AVFoundation
import XCTest
@testable import FastGym

/// Saved Form checks: the compact pose file, and the on-device store's list, updates and deletion.
@MainActor
final class LiftFormHistoryTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("LiftFormHistoryTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Fixtures

    private func frames(count: Int = 60, start: TimeInterval = 0) -> [PoseFrame] {
        (0..<count).map { index in
            let dip = 0.1 * sin(Double(index) / 6)
            var joints: [PoseJoint: CGPoint] = [
                .leftShoulder: CGPoint(x: 0.5, y: 0.30 + dip),
                .leftHip: CGPoint(x: 0.48, y: 0.55 + dip),
                .leftKnee: CGPoint(x: 0.55, y: 0.72),
                .leftAnkle: CGPoint(x: 0.5, y: 0.9),
            ]
            // A joint that drops out now and then, like a hand behind a plate.
            if index % 5 != 0 { joints[.leftWrist] = CGPoint(x: 0.52, y: 0.33 + dip) }
            return PoseFrame(time: start + Double(index) / 20, aspect: 9.0 / 16, joints: joints)
        }
    }

    private func summary(_ lift: LiftKind = .squat, cautionOnRep: Int? = 2) -> LiftFormSummary {
        let reps = (1...3).map { number in
            LiftRep(
                number: number, startTime: Double(number), bottomTime: Double(number) + 0.8, lockoutTime: Double(number) + 1.6,
                bottomAngle: 70, depth: 0.1,
                feedback: [
                    FormFeedback(check: .depth, level: .good, value: 0.1),
                    FormFeedback(check: .torsoLean, level: number == cautionOnRep ? .caution : .good, value: number == cautionOnRep ? 61 : 40),
                ]
            )
        }
        return LiftFormSummary(lift: lift, view: .side, reps: reps)
    }

    private let squat = LiftFormViewController.Exercise(id: "squat-id", name: "Barbell Squat", lift: .squat)

    // MARK: - Pose file

    func testPoseTrackRoundTripsWithinRounding() throws {
        let original = frames()
        let decoded = try PoseTrackFile.decode(PoseTrackFile.encode(original))
        XCTAssertEqual(decoded.count, original.count)
        for (a, b) in zip(original, decoded) {
            XCTAssertEqual(a.time, b.time, accuracy: 0.001)
            XCTAssertEqual(a.aspect, b.aspect, accuracy: 0.0001)
            XCTAssertEqual(Set(a.joints.keys), Set(b.joints.keys), "missing joints stay missing")
            for (joint, point) in a.joints {
                XCTAssertEqual(point.x, b.joints[joint]!.x, accuracy: 0.0001)
                XCTAssertEqual(point.y, b.joints[joint]!.y, accuracy: 0.0001)
            }
        }
    }

    func testPoseTrackIsSmall() throws {
        // A minute at the 20 fps analysis rate with every joint seen.
        let minute = (0..<1200).map { index in
            PoseFrame(time: Double(index) / 20, aspect: 9.0 / 16, joints: Dictionary(uniqueKeysWithValues: PoseJoint.allCases.map {
                ($0, CGPoint(x: 0.3 + 0.4 * Double.random(in: 0...1), y: 0.1 + 0.8 * Double.random(in: 0...1)))
            }))
        }
        let size = try PoseTrackFile.encode(minute).count
        XCTAssertLessThan(size, 400_000, "\(size) bytes for a minute of poses")
    }

    func testPoseTrackKeepsTrackedMovementWithoutInventingJoints() throws {
        for lift in [LiftKind.bench, .squat] {
            let frame = PoseFrame(time: 1, aspect: 0.75, joints: [:],
                                  movement: .init(lift: lift, imagePoint: CGPoint(x: 0.625, y: 0.375)))
            let decoded = try PoseTrackFile.decode(PoseTrackFile.encode([frame]))
            XCTAssertEqual(decoded, [frame])
        }
    }

    func testPoseTrackReadsPreviouslySavedBenchPlate() throws {
        let json = Data(#"{"version":1,"joints":["leftWrist"],"frames":[[1,0.75,-1,-1,0.625,0.375]]}"#.utf8)
        let compressed = try (json as NSData).compressed(using: .lzfse) as Data
        let decoded = try PoseTrackFile.decode(compressed)
        XCTAssertEqual(decoded.first?.movement, PoseFrame.Movement(lift: .bench, imagePoint: CGPoint(x: 0.625, y: 0.375)))
    }

    // MARK: - Store

    func testSaveListsNewestFirstAndReloadsFromDisk() async throws {
        let history = LiftFormHistory(directory: directory)
        let first = try await history.save(.init(frames: frames(), summary: summary(), exercise: squat, source: .camera, aspect: 9.0 / 16))
        let second = try await history.save(.init(frames: frames(), summary: summary(.bench), exercise: nil, source: .files, fingerprint: "abc", aspect: 9.0 / 16))
        XCTAssertEqual(history.records.map(\.id), [second.id, first.id])

        let reopened = LiftFormHistory(directory: directory)
        XCTAssertEqual(reopened.records.map(\.id), [second.id, first.id])
        XCTAssertEqual(reopened.record(fingerprint: "abc")?.id, second.id)
        let frames = try await reopened.loadFrames(first)
        XCTAssertEqual(frames.count, 60)
    }

    func testRecordKeepsTheListSnapshot() async throws {
        let history = LiftFormHistory(directory: directory)
        let record = try await history.save(.init(frames: frames(), summary: summary(), exercise: squat, source: .camera, aspect: 9.0 / 16))
        XCTAssertEqual(record.reps, 3)
        XCTAssertEqual(record.exerciseId, "squat-id")
        XCTAssertEqual(record.exerciseName, "Barbell Squat")
        XCTAssertFalse(record.detected)
        XCTAssertEqual(record.worstLevel, .caution)
        XCTAssertEqual(record.headline?.check, .torsoLean)
        XCTAssertEqual(record.findings.first { $0.check == "torsoLean" }?.reps, [2])
        XCTAssertEqual(record.exercise, squat)
        XCTAssertFalse(record.hasVideo, "a check without a recording has a skeleton replay")
    }

    func testDetectedLiftReopensWithDetection() async throws {
        let history = LiftFormHistory(directory: directory)
        let record = try await history.save(.init(frames: frames(), summary: summary(.deadlift), exercise: nil, source: .photos, aspect: 9.0 / 16))
        XCTAssertTrue(record.detected)
        XCTAssertNil(record.exercise)
        XCTAssertEqual(record.liftKind, .deadlift)
        XCTAssertEqual(record.exerciseName, LiftKind.deadlift.title)
    }

    func testFiltersByExerciseOrPlainLift() async throws {
        let history = LiftFormHistory(directory: directory)
        let mine = try await history.save(.init(frames: frames(), summary: summary(), exercise: squat, source: .camera, aspect: 0.5))
        let plain = try await history.save(.init(frames: frames(), summary: summary(), exercise: nil, source: .camera, aspect: 0.5))
        _ = try await history.save(.init(frames: frames(), summary: summary(.bench), exercise: nil, source: .camera, aspect: 0.5))
        XCTAssertEqual(history.records(for: squat).map(\.id), [mine.id])
        XCTAssertEqual(history.records(for: .init(id: nil, name: "Squat", lift: .squat)).map(\.id), [plain.id])
    }

    func testUpdateRefreshesSnapshotAndPostsChange() async throws {
        let history = LiftFormHistory(directory: directory)
        let record = try await history.save(.init(frames: frames(), summary: summary(), exercise: squat, source: .camera, aspect: 0.5))
        let changed = expectation(forNotification: LiftFormHistory.didChange, object: history)
        let bench = LiftFormViewController.Exercise(id: "bench-id", name: "Bench Press", lift: .bench)
        history.update(record.id, summary: summary(.bench, cautionOnRep: nil), exercise: bench)
        await fulfillment(of: [changed], timeout: 1)
        let updated = try XCTUnwrap(history.record(record.id))
        XCTAssertEqual(updated.lift, "bench")
        XCTAssertEqual(updated.exerciseName, "Bench Press")
        XCTAssertEqual(updated.worstLevel, .good)
        XCTAssertNil(updated.headline)
        XCTAssertEqual(LiftFormHistory(directory: directory).record(record.id)?.exerciseId, "bench-id", "updates are written to disk")
    }

    func testDeleteRemovesFilesAndEntry() async throws {
        let history = LiftFormHistory(directory: directory)
        let record = try await history.save(.init(frames: frames(), summary: summary(), exercise: squat, source: .camera, aspect: 0.5))
        XCTAssertTrue(FileManager.default.fileExists(atPath: history.posesURL(record.id).path))
        XCTAssertNotNil(history.thumbnail(record), "live sets get a skeleton thumbnail")
        history.delete(record.id)
        XCTAssertTrue(history.records.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.folder(record.id).path))
        XCTAssertTrue(LiftFormHistory(directory: directory).records.isEmpty)
    }

    func testIndexSkipsChecksWhosePosesAreMissing() async throws {
        let history = LiftFormHistory(directory: directory)
        let kept = try await history.save(.init(frames: frames(), summary: summary(), exercise: squat, source: .camera, aspect: 0.5))
        let lost = try await history.save(.init(frames: frames(), summary: summary(), exercise: squat, source: .camera, aspect: 0.5))
        try FileManager.default.removeItem(at: history.posesURL(lost.id))
        XCTAssertEqual(LiftFormHistory(directory: directory).records.map(\.id), [kept.id])
    }

    func testCameraExportsKeepOnlyTheSetWithTimesFromTheClipStart() async throws {
        let history = LiftFormHistory(directory: directory)
        // 10 s of recording; the set is 4–7 s. The source isn't a real video, so the export
        // fails and the check falls back to its skeleton replay, but the poses are saved.
        let source = directory.appendingPathComponent("not-a-video.mov")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: source)
        let record = try await history.save(.init(
            frames: frames(count: 200), summary: summary(), exercise: squat, source: .camera,
            video: TemporaryVideo(url: source), aspect: 0.5, keep: 4...7, originalDuration: 10
        ))
        let stored = try await history.loadFrames(record)
        XCTAssertEqual(stored.first?.time ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(stored.last?.time ?? -1, 3, accuracy: 0.001)
        XCTAssertEqual(stored.count, 61)
        let reopened = try XCTUnwrap(LiftFormHistory(directory: directory).record(record.id))
        XCTAssertEqual(reopened.savedRange, 4...7)
        XCTAssertEqual(reopened.originalDuration, 10)

        if history.savingClips.contains(record.id) {
            let finished = expectation(forNotification: LiftFormHistory.didChange, object: history) { _ in !history.savingClips.contains(record.id) }
            await fulfillment(of: [finished], timeout: 10)
        }
        XCTAssertEqual(history.record(record.id)?.hasVideo, false)
    }

    func testUploadRetainsFullVideoAndOriginalTimestampsAcrossReload() async throws {
        let history = LiftFormHistory(directory: directory)
        guard let fixture = Bundle(for: Self.self).url(forResource: "IMG_5502", withExtension: "mp4") else {
            throw XCTSkip("Optional form-check video fixture is not available.")
        }
        let duration = try await AVURLAsset(url: fixture).load(.duration).seconds
        let upload = try copyUpload(fixture)
        let record = try await history.save(.init(
            frames: frames(count: 200), summary: summary(), exercise: squat, source: .files,
            video: upload, aspect: 0.75, keep: 4...7, originalDuration: duration
        ))
        try FileManager.default.removeItem(at: upload.url)
        let reloaded = LiftFormHistory(directory: directory)
        let saved = try XCTUnwrap(reloaded.record(record.id))
        let url = try XCTUnwrap(reloaded.video(for: saved)?.url)
        let savedDuration = try await AVURLAsset(url: url).load(.duration).seconds
        XCTAssertEqual(savedDuration, duration, accuracy: 0.01)
        XCTAssertEqual(try Data(contentsOf: url), try Data(contentsOf: fixture))
        XCTAssertEqual(saved.savedRange, 4...7)
        XCTAssertEqual(saved.clipTimeOffset, 0)
        let poses = try await reloaded.loadFrames(saved)
        XCTAssertEqual(poses.count, 200)
        XCTAssertEqual(poses.last?.time ?? -1, 9.95, accuracy: 0.001)
    }

    func testUploadWithoutPosesStaysInHistoryEvenIfReplacementFails() async throws {
        let history = LiftFormHistory(directory: directory)
        guard let fixture = Bundle(for: Self.self).url(forResource: "IMG_5720", withExtension: "mp4") else {
            throw XCTSkip("Optional form-check video fixture is not available.")
        }
        let noReps = LiftFormSummary(lift: .bench, view: .unknown, reps: [])
        let record = try await history.save(.init(
            frames: [], summary: noReps, exercise: nil, source: .photos,
            fingerprint: "upload", video: try copyUpload(fixture), aspect: 0.56
        ))
        let poses = try await history.loadFrames(record)
        XCTAssertTrue(poses.isEmpty)
        XCTAssertTrue(record.hasVideo)
        let missing = TemporaryVideo(url: directory.appendingPathComponent("missing.mp4"))
        do {
            _ = try await history.save(.init(
                frames: [], summary: noReps, exercise: nil, source: .photos,
                fingerprint: "upload", video: missing, aspect: 0.56
            ), replacing: record.id)
            XCTFail("A failed copy must not replace the saved upload")
        } catch {
            XCTAssertEqual(history.records.map(\.id), [record.id])
        }
        try FileManager.default.removeItem(at: history.posesURL(record.id))
        let reloaded = LiftFormHistory(directory: directory)
        let saved = try XCTUnwrap(reloaded.record(fingerprint: "upload"))
        XCTAssertNotNil(reloaded.video(for: saved))
    }

    private func copyUpload(_ fixture: URL) throws -> TemporaryVideo {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(fixture.pathExtension)
        try FileManager.default.copyItem(at: fixture, to: url)
        return TemporaryVideo(url: url)
    }

    func testFingerprintMatchesSameFileOnly() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let a = directory.appendingPathComponent("a.mov"), b = directory.appendingPathComponent("b.mov"), c = directory.appendingPathComponent("c.mov")
        let bytes = Data((0..<3_000_000).map { UInt8($0 % 251) })
        try bytes.write(to: a)
        try bytes.write(to: b)
        var different = bytes
        different[different.count - 10] ^= 0xFF
        try different.write(to: c)
        XCTAssertNotNil(LiftFormHistory.fingerprint(of: a))
        XCTAssertEqual(LiftFormHistory.fingerprint(of: a), LiftFormHistory.fingerprint(of: b))
        XCTAssertNotEqual(LiftFormHistory.fingerprint(of: a), LiftFormHistory.fingerprint(of: c))
    }

    func testAccountsGetSeparateFolders() {
        XCTAssertNotEqual(LiftFormHistory.folderName("user:a|prod"), LiftFormHistory.folderName("user:b|prod"))
        XCTAssertEqual(LiftFormHistory.folderName("user:a|prod"), LiftFormHistory.folderName("user:a|prod"))
        XCTAssertFalse(LiftFormHistory.folderName("user:a|prod/../x").contains("/"))
    }
}
