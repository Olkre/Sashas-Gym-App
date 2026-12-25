import AVFoundation
import CryptoKit
import UIKit

// Saved Form checks. Body tracking (Vision over every frame) is the slow part
// of a check; rep counting, the form checks and the ideal-form fit are cheap
// math over the tracked poses. So each check keeps its pose track, a short
// clip of just the set, and a thumbnail. Reopening one skips body tracking,
// and improved checks re-score old recordings from the stored poses.
//
// Everything stays on this iPhone, in Application Support, scoped to the
// signed-in account.

/// One saved check: what the history lists show, and where its files are.
struct FormCheckRecord: Codable, Equatable, Identifiable, Sendable {
    enum Source: String, Codable, Sendable { case camera, photos, files }

    struct Finding: Codable, Equatable, Sendable {
        var check: String
        var level: Int
        var reps: [Int]
    }

    var id: UUID
    var createdAt: Date
    var exerciseId: String?
    var exerciseName: String
    var lift: String
    /// The person left the exercise on "Detect lift".
    var detected: Bool
    var source: Source
    /// Identifies an uploaded file, so picking the same video again opens this check.
    var fingerprint: String?
    /// Width ÷ height of the upright video or camera image.
    var aspect: Double
    /// False for live sets and while the clip is still being saved.
    var hasVideo: Bool
    /// The range saved from the original recording, whose timestamps start at zero.
    var savedRange: ClosedRange<TimeInterval>? = nil
    var originalDuration: TimeInterval? = nil
    /// New Photos and Files checks retain the full original. Older checks
    /// and camera captures can have a physically shortened clip instead.
    var originalVideoExtension: String? = nil
    // Snapshot for lists, refreshed each time the check is opened.
    var reps: Int
    var averageAscent: Double?
    var findings: [Finding]
    var analyzerVersion: Int
    var usesTrackedMovement: Bool? = nil

    var liftKind: LiftKind { LiftKind(rawValue: lift) ?? .squat }
    var clipTimeOffset: TimeInterval { originalVideoExtension == nil ? savedRange?.lowerBound ?? 0 : 0 }

    /// The exercise to reopen the report with; nil re-detects the lift.
    var exercise: LiftFormViewController.Exercise? {
        detected ? nil : LiftFormViewController.Exercise(id: exerciseId, name: exerciseName, lift: liftKind)
    }

    var worstLevel: FormFeedback.Level? {
        findings.compactMap { FormFeedback.Level(rawValue: $0.level) }.max()
    }

    /// The finding a list row leads with: the worst one, first in report order.
    var headline: FormFeedback? {
        guard let worst = worstLevel, worst > .good,
              let finding = findings.first(where: { $0.level == worst.rawValue }),
              let check = FormFeedback.Check(rawValue: finding.check) else { return nil }
        return FormFeedback(check: check, level: worst)
    }

    mutating func refresh(from summary: LiftFormSummary, exercise: LiftFormViewController.Exercise?) {
        reps = summary.reps.count
        averageAscent = summary.averageAscent
        usesTrackedMovement = summary.usesTrackedMovement
        findings = summary.findings.map {
            Finding(check: $0.feedback.check.rawValue, level: $0.feedback.level.rawValue, reps: $0.reps)
        }
        analyzerVersion = LiftFormHistory.analyzerVersion
        lift = summary.lift.rawValue
        detected = exercise == nil
        if let exercise {
            exerciseId = exercise.id
            exerciseName = exercise.name
        } else {
            exerciseId = nil
            exerciseName = summary.lift.title
        }
    }
}

// MARK: - Pose track file

/// Poses in a compact form: one row per frame, `[time, aspect, x, y, x, y, …]`
/// in `PoseJoint.allCases` order, −1 for a joint that wasn't seen. A measured
/// movement point can follow the joints as an optional x/y pair. Compressed
/// with LZFSE: about 50 KB per minute at 20 fps.
enum PoseTrackFile {
    private struct File: Codable {
        var version: Int
        var joints: [String]
        var frames: [[Float]]
        var movementLift: String?
    }

    static func encode(_ frames: [PoseFrame]) throws -> Data {
        let joints = PoseJoint.allCases
        let rows = frames.map { frame -> [Float] in
            var row: [Float] = [round(Float(frame.time), 1000), round(Float(frame.aspect), 10_000)]
            row.reserveCapacity(2 + joints.count * 2 + (frame.movement == nil ? 0 : 2))
            for joint in joints {
                if let point = frame.joints[joint] {
                    row.append(round(Float(point.x), 10_000))
                    row.append(round(Float(point.y), 10_000))
                } else {
                    row.append(-1)
                    row.append(-1)
                }
            }
            if let movement = frame.movement {
                row.append(round(Float(movement.imagePoint.x), 10_000))
                row.append(round(Float(movement.imagePoint.y), 10_000))
            }
            return row
        }
        let movementLift = frames.lazy.compactMap { $0.movement?.lift.rawValue }.first
        let json = try JSONEncoder().encode(File(version: 1, joints: joints.map(\.rawValue),
                                                 frames: rows, movementLift: movementLift))
        return try (json as NSData).compressed(using: .lzfse) as Data
    }

    static func decode(_ data: Data) throws -> [PoseFrame] {
        let json = try (data as NSData).decompressed(using: .lzfse) as Data
        let file = try JSONDecoder().decode(File.self, from: json)
        // Columns follow the file's joint list, so a renamed or added joint can't shift them.
        let joints = file.joints.map(PoseJoint.init(rawValue:))
        // Older files with trailing x/y stored the bench plate center.
        let movementLift = file.movementLift.flatMap(LiftKind.init(rawValue:)) ?? .bench
        return file.frames.compactMap { row in
            let movementIndex = 2 + joints.count * 2
            guard row.count >= movementIndex else { return nil }
            var points: [PoseJoint: CGPoint] = [:]
            for (index, joint) in joints.enumerated() {
                let x = row[2 + index * 2], y = row[3 + index * 2]
                if let joint, x >= 0, y >= 0 { points[joint] = CGPoint(x: Double(x), y: Double(y)) }
            }
            let movement = row.count >= movementIndex + 2
                ? PoseFrame.Movement(lift: movementLift,
                                     imagePoint: CGPoint(x: Double(row[movementIndex]), y: Double(row[movementIndex + 1])))
                : nil
            return PoseFrame(time: Double(row[0]), aspect: Double(row[1]), joints: points, movement: movement)
        }
    }

    private static func round(_ value: Float, _ scale: Float) -> Float {
        (value * scale).rounded() / scale
    }
}

// MARK: - Temporary videos

/// A picked video copied into `LiftFormViewController.videoDirectory`. The file
/// is deleted once nothing holds it: the report playing it and the save
/// exporting its clip each keep a reference, so neither cuts off the other.
final class TemporaryVideo: @unchecked Sendable {
    let url: URL

    init(url: URL) {
        self.url = url
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

// MARK: - Store

/// The saved checks for one account, newest first. Posts `didChange` on the
/// main queue whenever the list changes.
@MainActor
final class LiftFormHistory {
    static let didChange = Notification.Name("FastGymFormCheckHistoryDidChange")
    /// Bump when the analysis changes enough that saved summaries should be refreshed.
    static let analyzerVersion = 1
    /// The saved clip is re-encoded to fit this size: enough to judge form, a few MB per set.
    static let clipPreset = AVAssetExportPreset1280x720

    private static var stores: [String: LiftFormHistory] = [:]

    #if DEBUG
    /// Set by `-FastGymFormCheckDemo history`, so demo checks never mix with the account's own.
    static var demoAccount: String?
    #endif

    /// The history for the account signed in to `store` (or a local one when signed out).
    static func current(_ store: GymStore?) -> LiftFormHistory {
        var account = store?.workoutJournalAccountKey ?? "local"
        #if DEBUG
        if let demoAccount { account = demoAccount }
        #endif
        if let existing = stores[account] { return existing }
        let history = LiftFormHistory(directory: defaultRoot.appendingPathComponent(folderName(account), isDirectory: true))
        stores[account] = history
        return history
    }

    nonisolated static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FormChecks", isDirectory: true)
    }

    /// Account keys hold characters that don't belong in a path; a hash keeps them apart.
    nonisolated static func folderName(_ account: String) -> String {
        SHA256.hash(data: Data(account.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    let directory: URL
    private(set) var records: [FormCheckRecord] = []
    /// Checks whose clip is still being exported.
    private(set) var savingClips: Set<UUID> = []
    private let thumbnails = NSCache<NSUUID, UIImage>()

    init(directory: URL) {
        self.directory = directory
        records = Self.readIndex(in: directory)
    }

    // MARK: Reading

    func record(_ id: UUID) -> FormCheckRecord? {
        records.first { $0.id == id }
    }

    /// Checks of this exercise (by catalog id), or of this lift for a plain lift without one.
    func records(for exercise: LiftFormViewController.Exercise) -> [FormCheckRecord] {
        records.filter { record in
            if let id = exercise.id { return record.exerciseId == id }
            return record.exerciseId == nil && record.liftKind == exercise.lift
        }
    }

    func record(fingerprint: String) -> FormCheckRecord? {
        records.first { $0.fingerprint == fingerprint }
    }

    nonisolated func folder(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    nonisolated func clipURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("clip.mp4") }
    nonisolated func posesURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("poses.lzfse") }
    nonisolated func thumbnailURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("thumb.jpg") }

    /// The saved upload or the camera clip once it has finished exporting.
    func video(for record: FormCheckRecord) -> (url: URL, aspect: Double)? {
        guard record.hasVideo else { return nil }
        let url = Self.originalVideoURL(for: record, in: directory) ?? clipURL(record.id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return (url, record.aspect)
    }

    private static func originalVideoURL(for record: FormCheckRecord, in directory: URL) -> URL? {
        guard let ext = record.originalVideoExtension else { return nil }
        return directory.appendingPathComponent(record.id.uuidString, isDirectory: true)
            .appendingPathComponent("original").appendingPathExtension(ext)
    }

    /// The stored poses, read and decoded off the main thread.
    func loadFrames(_ record: FormCheckRecord) async throws -> [PoseFrame] {
        let url = posesURL(record.id)
        return try await Task.detached(priority: .userInitiated) {
            try PoseTrackFile.decode(Data(contentsOf: url))
        }.value
    }

    func thumbnail(_ record: FormCheckRecord) -> UIImage? {
        if let cached = thumbnails.object(forKey: record.id as NSUUID) { return cached }
        guard let image = UIImage(contentsOfFile: thumbnailURL(record.id).path) else { return nil }
        thumbnails.setObject(image, forKey: record.id as NSUUID)
        return image
    }

    // MARK: Writing

    /// What a new check needs saved.
    struct NewCheck {
        var frames: [PoseFrame]
        var summary: LiftFormSummary
        var exercise: LiftFormViewController.Exercise?
        var source: FormCheckRecord.Source
        var fingerprint: String?
        /// The recording, for uploads. Live sets have none yet.
        var video: TemporaryVideo?
        var aspect: Double
        /// The part to keep (the set plus padding); nil keeps the whole recording.
        var keep: ClosedRange<TimeInterval>?
        var originalDuration: TimeInterval?
        /// Where the thumbnail is taken: the bottom of the rep that shows the most.
        var thumbnailTime: TimeInterval?

        init(frames: [PoseFrame], summary: LiftFormSummary, exercise: LiftFormViewController.Exercise?, source: FormCheckRecord.Source,
             fingerprint: String? = nil, video: TemporaryVideo? = nil, aspect: Double, keep: ClosedRange<TimeInterval>? = nil,
             originalDuration: TimeInterval? = nil, thumbnailTime: TimeInterval? = nil) {
            self.frames = frames
            self.summary = summary
            self.exercise = exercise
            self.source = source
            self.fingerprint = fingerprint
            self.video = video
            self.aspect = aspect
            self.keep = keep
            self.originalDuration = originalDuration
            self.thumbnailTime = thumbnailTime
        }
    }

    /// Publishes an upload only after its original and poses are on disk.
    /// Camera recordings keep exporting their shorter clip in the background.
    func save(_ new: NewCheck, replacing: UUID? = nil) async throws -> FormCheckRecord {
        let id = UUID()
        let folder = folder(id)
        var record = FormCheckRecord(
            id: id, createdAt: Date(), exerciseId: nil, exerciseName: "", lift: new.summary.lift.rawValue,
            detected: true, source: new.source, fingerprint: new.fingerprint, aspect: new.aspect, hasVideo: false,
            reps: 0, averageAscent: nil, findings: [], analyzerVersion: Self.analyzerVersion
        )
        record.refresh(from: new.summary, exercise: new.exercise)
        if new.video != nil {
            record.savedRange = new.keep
            record.originalDuration = new.originalDuration
        }
        if let video = new.video, new.source != .camera {
            let ext = video.url.pathExtension
            record.originalVideoExtension = (1...12).contains(ext.count) && ext.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
            } ? ext : "mov"
            record.hasVideo = true
        }
        let originalURL = Self.originalVideoURL(for: record, in: directory)
        let offset = record.clipTimeOffset
        let frames = (new.video == nil || originalURL != nil) ? new.frames : new.frames.compactMap { frame in
            if let keep = new.keep, !keep.contains(frame.time) { return nil }
            var shifted = frame
            shifted.time -= offset
            return shifted
        }
        let posesURL = posesURL(id)
        do {
            let video = new.video
            try await Task.detached(priority: .userInitiated) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                if let originalURL, let video {
                    try FileManager.default.copyItem(at: video.url, to: originalURL)
                }
                try PoseTrackFile.encode(frames).write(to: posesURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }.value
            let updated = [record] + records.filter { $0.id != replacing }
            try writeIndex(updated)
            records = updated
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        if let replacing { removeMedia(replacing) }

        let thumbnailFrame = new.thumbnailTime.flatMap { time in
            PoseFrame.nearestIndex(new.frames, to: time).map { new.frames[$0] }
        } ?? new.frames.dropFirst(new.frames.count / 2).first
        let thumbnailTime = (new.thumbnailTime ?? thumbnailFrame?.time ?? 0) - offset
        if let originalURL {
            notify()
            Task { [weak self] in
                let image = await Self.videoThumbnail(originalURL, at: thumbnailTime)
                self?.storeThumbnail(image, fallback: thumbnailFrame, id: id)
            }
        } else if let video = new.video {
            savingClips.insert(id)
            notify()
            Task { [weak self] in
                await self?.saveClip(id: id, video: video, keep: new.keep, thumbnailTime: thumbnailTime, fallback: thumbnailFrame)
            }
        } else {
            if let thumbnailFrame { saveSkeletonThumbnail(id: id, frame: thumbnailFrame) }
            notify()
        }
        return record
    }

    private func saveClip(id: UUID, video: TemporaryVideo, keep: ClosedRange<TimeInterval>?, thumbnailTime: TimeInterval, fallback: PoseFrame?) async {
        let clipURL = clipURL(id)
        let exported = await Self.exportClip(from: video.url, to: clipURL, keep: keep)
        let thumbnail = exported ? await Self.videoThumbnail(clipURL, at: thumbnailTime) : nil
        savingClips.remove(id)
        // Deleted while exporting: drop what was written.
        guard let index = records.firstIndex(where: { $0.id == id }) else {
            try? FileManager.default.removeItem(at: folder(id))
            return
        }
        records[index].hasVideo = exported
        writeIndex()
        storeThumbnail(thumbnail, fallback: fallback, id: id)
    }

    private func storeThumbnail(_ thumbnail: UIImage?, fallback: PoseFrame?, id: UUID) {
        guard record(id) != nil else { return }
        if let thumbnail, let data = thumbnail.jpegData(compressionQuality: 0.8) {
            try? data.write(to: thumbnailURL(id), options: .atomic)
            thumbnails.setObject(thumbnail, forKey: id as NSUUID)
        } else if let fallback {
            saveSkeletonThumbnail(id: id, frame: fallback)
        }
        notify()
    }

    /// Exercise changed, or the analysis was redone: keeps the list's snapshot in step.
    func update(_ id: UUID, summary: LiftFormSummary, exercise: LiftFormViewController.Exercise?) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        var record = records[index]
        record.refresh(from: summary, exercise: exercise)
        guard record != records[index] else { return }
        records[index] = record
        writeIndex()
        notify()
    }

    func delete(_ id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records.remove(at: index)
        writeIndex()
        removeMedia(id)
        notify()
    }

    private func removeMedia(_ id: UUID) {
        thumbnails.removeObject(forKey: id as NSUUID)
        // A clip still exporting is removed when the export finishes.
        if !savingClips.contains(id) { try? FileManager.default.removeItem(at: folder(id)) }
    }

    private func notify() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    // MARK: Files

    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    private static func readIndex(in directory: URL) -> [FormCheckRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("index.json")),
              let records = try? decoder.decode([FormCheckRecord].self, from: data) else { return [] }
        return records
            .filter { record in
                let poses = directory.appendingPathComponent(record.id.uuidString).appendingPathComponent("poses.lzfse")
                return FileManager.default.fileExists(atPath: poses.path)
                    || originalVideoURL(for: record, in: directory).map { FileManager.default.fileExists(atPath: $0.path) } == true
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func writeIndex() {
        do {
            try writeIndex(records)
        } catch {
            assertionFailure("Couldn't save the Form check index: \(error)")
        }
    }

    private func writeIndex(_ records: [FormCheckRecord]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(records)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var directory = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
        try data.write(to: indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Media

    /// Re-encodes the kept part to `clipPreset` (exact cut, a few MB), or keeps the
    /// original's quality when that preset can't handle the file.
    nonisolated static func exportClip(from source: URL, to destination: URL, keep: ClosedRange<TimeInterval>?) async -> Bool {
        let asset = AVURLAsset(url: source)
        let compatible = await AVAssetExportSession.compatibility(ofExportPreset: clipPreset, with: asset, outputFileType: .mp4)
        let preset = compatible ? clipPreset : AVAssetExportPresetPassthrough
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { return false }
        try? FileManager.default.removeItem(at: destination)
        session.outputURL = destination
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        if let keep {
            session.timeRange = CMTimeRange(start: CMTime(seconds: keep.lowerBound, preferredTimescale: 600),
                                            end: CMTime(seconds: keep.upperBound, preferredTimescale: 600))
        }
        let box = ExportSessionBox(session)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            box.session.exportAsynchronously { continuation.resume() }
        }
        return box.session.status == .completed
    }

    private final class ExportSessionBox: @unchecked Sendable {
        let session: AVAssetExportSession
        init(_ session: AVAssetExportSession) { self.session = session }
    }

    nonisolated static func videoThumbnail(_ url: URL, at time: TimeInterval) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        guard let image = try? await generator.image(at: CMTime(seconds: max(0, time), preferredTimescale: 600)).image else { return nil }
        return UIImage(cgImage: image)
    }

    /// Live sets have no video: draw the tracked skeleton on black instead.
    private func saveSkeletonThumbnail(id: UUID, frame: PoseFrame) {
        let size = CGSize(width: 180, height: 180)
        let overlay = PoseOverlayView(frame: CGRect(origin: .zero, size: size))
        overlay.backgroundColor = .black
        overlay.fillsBounds = false
        overlay.imageAspect = frame.aspect
        overlay.show(frame)
        overlay.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(size: size).image { overlay.layer.render(in: $0.cgContext) }
        if let data = image.jpegData(compressionQuality: 0.85) {
            try? FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
            try? data.write(to: thumbnailURL(id), options: .atomic)
        }
        thumbnails.setObject(image, forKey: id as NSUUID)
    }

    // MARK: Fingerprints

    /// Size plus the first and last MB: tells videos apart without reading all of a large file.
    nonisolated static func fingerprint(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        var hasher = SHA256()
        hasher.update(data: Data(String(size).utf8))
        let chunk: UInt64 = 1 << 20
        try? handle.seek(toOffset: 0)
        if let head = try? handle.read(upToCount: Int(chunk)) { hasher.update(data: head) }
        if size > chunk * 2 {
            try? handle.seek(toOffset: size - chunk)
            if let tail = try? handle.read(upToCount: Int(chunk)) { hasher.update(data: tail) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Display

extension FormCheckRecord {
    var dateTitle: String { Self.dateTitle(createdAt) }

    /// "Today, 18:04", "Yesterday, 07:30", or "Mon 3 Nov, 18:04".
    static func dateTitle(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(AppLanguage.locale))
        if calendar.isDateInToday(date) { return String(format: AppLanguage.text("Today, %@"), time) }
        if calendar.isDateInYesterday(date) { return String(format: AppLanguage.text("Yesterday, %@"), time) }
        var style = Date.FormatStyle(locale: AppLanguage.locale).weekday(.abbreviated).day().month(.abbreviated)
        if !calendar.isDate(date, equalTo: Date(), toGranularity: .year) { style = style.year() }
        return "\(date.formatted(style)), \(time)"
    }

    /// "5 reps · Chest dropped" or "5 reps · Looks good".
    var resultLine: String {
        guard self.reps > 0 else { return AppLanguage.text("No reps found") }
        let unit = liftKind == .bench && usesTrackedMovement == true
            ? AppLanguage.countUnit(reps, english: ("press cycle", "press cycles"), ukrainian: ("цикл жиму", "цикли жиму", "циклів жиму"))
            : AppLanguage.countUnit(reps, english: ("rep", "reps"), ukrainian: ("повторення", "повторення", "повторень"))
        let status = findings.isEmpty ? AppLanguage.text("Form unscored") : AppLanguage.text("No issues flagged")
        return "\(reps) \(unit) · " + (headline?.title ?? status)
    }
}
