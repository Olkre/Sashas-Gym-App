import AVFoundation
import ImageIO
import Vision
#if canImport(UIKit)
import UIKit
#endif

// On-device body tracking for Form check: Vision's human body pose request on
// live camera frames (LiftFormCamera) or on a video from the photo library
// (LiftFormVideo). Nothing leaves the phone.

/// Finds the lifter in one image with `VNDetectHumanBodyPoseRequest`.
final class BodyPoseDetector {
    /// Joints Vision is less sure about than this are dropped.
    static let minimumConfidence: Float = 0.25
    private let request = VNDetectHumanBodyPoseRequest()
    private var lastBenchPose: PoseFrame?

    func detect(_ pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation, time: TimeInterval, aspect: Double, lift: LiftKind) -> PoseFrame? {
        if let lastBenchPose, time < lastBenchPose.time || time - lastBenchPose.time > 0.45 {
            self.lastBenchPose = nil
        }
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observations = request.results else { return nil }
        let frames = observations.compactMap { Self.frame(from: $0, time: time, aspect: aspect) }
        let result = Self.lifter(in: frames, lift: lift, following: lastBenchPose)
        if lift == .bench, let result { lastBenchPose = result }
        return result
    }

    static func lifter(in frames: [PoseFrame], lift: LiftKind, following previous: PoseFrame? = nil) -> PoseFrame? {
        guard lift == .bench else { return frames.max { size(of: $0) < size(of: $1) } }
        let candidates = frames.filter { frame in
            guard let shoulders = frame.shoulders, let wrists = frame.wrists,
                  let torso = frame.torsoLength, frame.elbowAngle != nil else { return false }
            // A head/foot view foreshortens the torso. Raised hands alone also
            // describe the standing spotter when they reach for the bar.
            return (frame.torsoLean ?? 0) >= 55
                || ((frame.shoulderSpread ?? 0) >= 1.05 && shoulders.y - wrists.y > torso * 0.25)
        }
        if let previous, let hips = previous.hips, let torso = previous.torsoLength {
            return candidates.compactMap { frame -> (PoseFrame, Double)? in
                guard let nextHips = frame.hips, let nextTorso = frame.torsoLength,
                      (0.55...1.8).contains(nextTorso / torso) else { return nil }
                let distance = PoseMath.distance(hips, nextHips)
                return distance <= torso * 0.55 ? (frame, distance) : nil
            }.min { $0.1 < $1.1 }?.0
        }
        return candidates.max { size(of: $0) < size(of: $1) }
    }

    static func frame(from observation: VNHumanBodyPoseObservation, time: TimeInterval, aspect: Double) -> PoseFrame? {
        guard let points = try? observation.recognizedPoints(.all) else { return nil }
        var joints: [PoseJoint: CGPoint] = [:]
        for joint in PoseJoint.allCases {
            guard let point = points[joint.visionName], point.confidence >= minimumConfidence else { continue }
            // Vision's origin is bottom left; Form check uses top left like UIKit.
            joints[joint] = CGPoint(x: point.location.x, y: 1 - point.location.y)
        }
        guard joints.count >= 4 else { return nil }
        return PoseFrame(time: time, aspect: aspect, joints: joints)
    }

    static func size(of frame: PoseFrame) -> Double {
        let xs = frame.joints.values.map { $0.x * frame.aspect }, ys = frame.joints.values.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return 0 }
        return Double((maxX - minX) * (maxY - minY)) * Double(frame.joints.count)
    }
}

extension PoseJoint {
    var visionName: VNHumanBodyPoseObservation.JointName {
        switch self {
        case .nose: .nose
        case .neck: .neck
        case .root: .root
        case .leftShoulder: .leftShoulder
        case .rightShoulder: .rightShoulder
        case .leftElbow: .leftElbow
        case .rightElbow: .rightElbow
        case .leftWrist: .leftWrist
        case .rightWrist: .rightWrist
        case .leftHip: .leftHip
        case .rightHip: .rightHip
        case .leftKnee: .leftKnee
        case .rightKnee: .rightKnee
        case .leftAnkle: .leftAnkle
        case .rightAnkle: .rightAnkle
        }
    }
}

// MARK: - Video

enum LiftFormVideoError: LocalizedError {
    case noVideoTrack
    case unreadable

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: AppLanguage.text("This file has no video.")
        case .unreadable: AppLanguage.text("Couldn't read this video.")
        }
    }
}

enum LiftFormVideo {
    struct Result: Sendable {
        let frames: [PoseFrame]
        /// Width ÷ height of the upright video.
        let aspect: Double
        let duration: TimeInterval
    }

    /// Frames per second analyzed; enough for rep timing and far quicker than every frame.
    static let analysisRate = 20.0

    /// Runs body tracking over a video file, off the main thread.
    static func detectPoses(in url: URL, lift: LiftKind, progress: @escaping @Sendable (Double) -> Void) async throws -> Result {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw LiftFormVideoError.noVideoTrack }
        let (naturalSize, transform) = try await track.load(.naturalSize, .preferredTransform)
        let duration = try await asset.load(.duration).seconds
        let orientation = orientation(for: transform)
        let upright = uprightSize(naturalSize, orientation: orientation)
        guard upright.width > 0, upright.height > 0 else { throw LiftFormVideoError.unreadable }
        let aspect = Double(upright.width / upright.height)

        let detector = BodyPoseDetector()
        var frames: [PoseFrame] = []
        let poseProgress = lift == .deadlift ? 1.0 : 0.75
        try readFrames(asset, track: track, rate: analysisRate, duration: duration, progress: { progress($0 * poseProgress) }) { pixels, time in
            if let frame = detector.detect(pixels, orientation: orientation, time: time, aspect: aspect, lift: lift) {
                frames.append(frame)
            }
        }
        let poseAnalysis = LiftFormAnalyzer.analyze(frames, lift: lift, recording: duration.isFinite && duration > 0 ? 0...duration : nil)
        let poseReps = poseAnalysis.analyzer.finish().reps
        if lift == .bench, poseReps.isEmpty {
            let tracker = BenchPlateTracker(aspect: aspect)
            try readFrames(asset, track: track, rate: 10, duration: duration, progress: { progress(0.75 + $0 * 0.25) }) { pixels, time in
                tracker.add(pixels, orientation: orientation, time: time)
            }
            if let barFrames = tracker.setFrames() { frames = barFrames }
        } else if lift == .squat {
            let set = poseAnalysis.analyzer.frames
            let gaps = zip(set, set.dropFirst()).contains { $1.time - $0.time > 0.45 }
            if poseReps.isEmpty || gaps {
                let tracker = SquatGripTracker(aspect: aspect)
                try readFrames(asset, track: track, rate: 10, duration: duration, progress: { progress(0.75 + $0 * 0.25) }) { pixels, time in
                    let pose = PoseFrame.nearestIndex(frames, to: time).flatMap { index in
                        abs(frames[index].time - time) < 0.12 ? frames[index] : nil
                    }
                    tracker.add(pixels, orientation: orientation, time: time, pose: pose)
                }
                if let grip = tracker.bestTrack(), grip.reps > poseReps.count { frames = grip.frames }
            }
        }
        progress(1)
        return Result(frames: frames, aspect: aspect, duration: duration)
    }

    private static func readFrames(_ asset: AVAsset, track: AVAssetTrack, rate: Double, duration: TimeInterval,
                                   progress: (Double) -> Void, process: (CVPixelBuffer, TimeInterval) -> Void) throws {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw LiftFormVideoError.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? LiftFormVideoError.unreadable }

        var lastTime = -Double.infinity
        while let sample = output.copyNextSampleBuffer() {
            if Task.isCancelled {
                reader.cancelReading()
                throw CancellationError()
            }
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard time.isFinite, time - lastTime >= 1 / rate - 0.002,
                  let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            lastTime = time
            autoreleasepool { process(pixels, time) }
            if duration > 0 { progress(min(1, time / duration)) }
        }
        if reader.status == .failed { throw reader.error ?? LiftFormVideoError.unreadable }
    }

    /// The orientation Vision needs to see a video track upright, from its preferred transform.
    static func orientation(for transform: CGAffineTransform) -> CGImagePropertyOrientation {
        switch (transform.a.rounded(), transform.b.rounded(), transform.c.rounded(), transform.d.rounded()) {
        case (0, 1, -1, 0): .right
        case (0, -1, 1, 0): .left
        case (-1, 0, 0, -1): .down
        default: .up
        }
    }

    static func uprightSize(_ size: CGSize, orientation: CGImagePropertyOrientation) -> CGSize {
        switch orientation {
        case .left, .right, .leftMirrored, .rightMirrored: CGSize(width: abs(size.height), height: abs(size.width))
        default: CGSize(width: abs(size.width), height: abs(size.height))
        }
    }
}

/// Vision can follow the image patch around a loaded grip when the rack
/// hides the lifter's joints. The tracked point supplies timing only.
private final class SquatGripTracker {
    private struct Track {
        let handler: VNSequenceRequestHandler
        let request: VNTrackObjectRequest
        var frames: [PoseFrame]
    }

    private let aspect: Double
    private var active: [PoseJoint: Track] = [:]
    private var best: (frames: [PoseFrame], reps: Int, start: TimeInterval)?

    init(aspect: Double) {
        self.aspect = aspect
    }

    func add(_ pixels: CVPixelBuffer, orientation: CGImagePropertyOrientation, time: TimeInterval, pose: PoseFrame?) {
        for joint in [PoseJoint.leftWrist, .rightWrist] {
            if var track = active.removeValue(forKey: joint) {
                if let point = Self.follow(&track, pixels: pixels, orientation: orientation) {
                    track.frames.append(PoseFrame(time: time, aspect: aspect, joints: [:],
                                                  movement: .init(lift: .squat, imagePoint: point)))
                    active[joint] = track
                    continue
                }
                consider(track.frames)
            }
            guard let pose, let wrist = pose.joints[joint], let torso = pose.torsoLength,
                  let shoulders = pose.shoulders, let lean = pose.torsoLean, lean < 50,
                  abs(wrist.y - shoulders.y) < torso else { continue }
            let width = min(0.16, max(0.07, torso / aspect * 0.55))
            let rect = CGRect(x: wrist.x - width / 2, y: 1 - wrist.y - width / 2,
                              width: width, height: width)
            guard CGRect(x: 0, y: 0, width: 1, height: 1).contains(rect) else { continue }
            let request = VNTrackObjectRequest(detectedObjectObservation: VNDetectedObjectObservation(boundingBox: rect))
            request.trackingLevel = .accurate
            var track = Track(handler: VNSequenceRequestHandler(), request: request, frames: [])
            if let point = Self.follow(&track, pixels: pixels, orientation: orientation) {
                track.frames.append(PoseFrame(time: time, aspect: aspect, joints: [:],
                                              movement: .init(lift: .squat, imagePoint: point)))
                active[joint] = track
            }
        }
    }

    func bestTrack() -> (frames: [PoseFrame], reps: Int)? {
        for track in active.values { consider(track.frames) }
        return best.map { ($0.frames, $0.reps) }
    }

    private func consider(_ frames: [PoseFrame]) {
        guard frames.count >= 24 else { return }
        let analyzer = LiftFormAnalyzer.analyze(frames, lift: .squat).analyzer
        let reps = analyzer.finish().reps
        let main = LiftSetTrim.mainSet(reps)
        guard main.count >= 2, let start = main.first?.startTime, let end = main.last?.lockoutTime else { return }
        if let best, main.count < best.reps || (main.count == best.reps && start >= best.start) { return }
        best = (frames.filter { (start - 1.5...end + 1.5).contains($0.time) }, main.count, start)
    }

    private static func follow(_ track: inout Track, pixels: CVPixelBuffer,
                               orientation: CGImagePropertyOrientation) -> CGPoint? {
        do {
            try track.handler.perform([track.request], on: pixels, orientation: orientation)
        } catch {
            return nil
        }
        guard let observation = track.request.results?.first as? VNDetectedObjectObservation,
              observation.confidence >= 0.55, !observation.boundingBox.isEmpty else { return nil }
        let box = observation.boundingBox
        let point = CGPoint(x: box.midX, y: 1 - box.midY)
        if let previous = track.frames.last?.movement?.imagePoint, hypot(point.x - previous.x, point.y - previous.y) > 0.09 {
            return nil
        }
        track.request.inputObservation = observation
        return point
    }
}

// MARK: - Live camera

#if canImport(UIKit)
/// The camera session behind the live Form check screen. Frames arrive upright
/// (portrait) on a background queue, go through Vision there, and each result is
/// handed to `onFrame` on the main queue.
final class LiftFormCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "fastgym.formcheck.session")
    private let videoQueue = DispatchQueue(label: "fastgym.formcheck.video", qos: .userInitiated)
    private let detector = BodyPoseDetector()
    private let lift: LiftKind
    private var input: AVCaptureDeviceInput?
    // The writer and pose timestamps use the same samples on videoQueue.
    private var recording: TemporaryVideo?
    private var writer: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?
    private var firstSampleTime: CMTime?
    private var acceptsSamples = true
    /// Main queue: the detected body (nil when nobody was found) and the frame's width ÷ height.
    var onFrame: (@MainActor (PoseFrame?, Double) -> Void)?
    private(set) var position: AVCaptureDevice.Position = .back

    init(lift: LiftKind) {
        self.lift = lift
        super.init()
    }

    static var isAvailable: Bool {
        AVCaptureDevice.default(for: .video) != nil
    }

    /// Sets up the session for `position`; call off the main thread or accept a short pause.
    func configure(position: AVCaptureDevice.Position, completion: @escaping @MainActor (Bool) -> Void) {
        sessionQueue.async { [self] in
            let ok = self.configureSession(position: position)
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(ok) } }
        }
    }

    private func configureSession(position: AVCaptureDevice.Position) -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        if let input { session.removeInput(input) }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let newInput = try? AVCaptureDeviceInput(device: device), session.canAddInput(newInput) else {
            if let input, session.canAddInput(input) { session.addInput(input) }
            return false
        }
        session.addInput(newInput)
        input = newInput
        self.position = position
        if !session.outputs.contains(output) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: videoQueue)
            guard session.canAddOutput(output) else { return false }
            session.addOutput(output)
        }
        if let connection = output.connection(with: .video) {
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = position == .front
            }
        }
        return true
    }

    func start() {
        sessionQueue.async { [session] in
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
        videoQueue.async { [self] in
            acceptsSamples = false
            discardRecording()
        }
    }

    func resetRecording(completion: @escaping @MainActor () -> Void) {
        videoQueue.async { [self] in
            discardRecording()
            DispatchQueue.main.async { completion() }
        }
    }

    private func discardRecording() {
        if writer?.status == .writing { writer?.cancelWriting() }
        writer = nil
        writerInput = nil
        recording = nil
        firstSampleTime = nil
    }

    func finishRecording() async -> TemporaryVideo? {
        await withCheckedContinuation { continuation in
            videoQueue.async { [self] in
                acceptsSamples = false
                guard let writer, writer.status == .writing, let recording else {
                    discardRecording()
                    continuation.resume(returning: nil)
                    return
                }
                writerInput?.markAsFinished()
                writer.finishWriting { [self] in
                    videoQueue.async {
                        let finished = self.writer?.status == .completed ? recording : nil
                        self.discardRecording()
                        continuation.resume(returning: finished)
                    }
                }
            }
        }
    }

    private func startRecording(at time: CMTime, width: Int, height: Int) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        let file = TemporaryVideo(url: url)
        guard let writer = try? AVAssetWriter(url: url, fileType: .mp4) else { return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000],
        ])
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { return }
        writer.add(input)
        guard writer.startWriting() else { return }
        writer.startSession(atSourceTime: time)
        recording = file
        self.writer = writer
        writerInput = input
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard acceptsSamples, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        guard width > 0, height > 0 else { return }
        let aspect = Double(width) / Double(height)
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard timestamp.seconds.isFinite else { return }
        if firstSampleTime == nil {
            firstSampleTime = timestamp
            startRecording(at: timestamp, width: width, height: height)
        }
        if writerInput?.isReadyForMoreMediaData == true { _ = writerInput?.append(sampleBuffer) }
        let time = (timestamp - (firstSampleTime ?? timestamp)).seconds
        let frame = detector.detect(pixels, orientation: .up, time: time, aspect: aspect, lift: lift)
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onFrame?(frame, aspect) }
        }
    }
}

/// A view whose layer shows the camera.
final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}
#endif
