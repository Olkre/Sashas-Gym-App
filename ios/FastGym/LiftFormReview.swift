import AVFoundation
import CryptoKit
import UIKit

// Coach review of a Form check. The on-device analyzer stays the source of
// truth for what it measures; a vision model (Convex `formReview:review`)
// explains and prioritises those measurements and adds what only the picture
// shows. It gets two things: the measurements as JSON, and one contact
// sheet of numbered stills (the first, worst and last rep at five phases)
// with the tracked skeleton and the ideal-form reference drawn on. The
// review is saved with the check, so reopening it costs nothing.

// MARK: - Review

struct FormReview: Codable, Equatable, Sendable {
    enum Verdict: String, Codable, Sendable { case solid, minor, needsWork, unclear }
    enum Confidence: String, Codable, Sendable { case low, medium, high }

    struct Cue: Codable, Equatable, Sendable {
        var title: String
        var detail: String
        var evidence: [String]
        var reps: [Int]
        var panels: [Int]
    }

    struct Visual: Codable, Equatable, Sendable {
        var panel: Int
        var note: String
    }

    var headline: String
    var verdict: Verdict
    var cues: [Cue]
    var visual: [Visual]
    var trend: String?
    var limits: [String]
    var confidence: Confidence
}

/// A review kept with its check, and what it was made from.
struct StoredFormReview: Codable, Equatable, Sendable {
    var review: FormReview
    var model: String
    var promptVersion: Int
    var language: String
    /// Hash of the measurements sent, so a review of different numbers shows as out of date.
    var inputHash: String
    var createdAt: Date
    /// When each numbered still was taken, in the check's own time.
    var panelTimes: [TimeInterval]
}

/// `formReview:review`'s answer.
struct FormReviewResponse: Decodable {
    var review: FormReview
    var model: String
    var promptVersion: Int
}

// MARK: - Panels

/// One numbered still on the contact sheet.
struct FormReviewPanel: Equatable, Sendable {
    enum Phase: String, Sendable { case top, descent, bottom, ascent, lockout }

    let number: Int
    let rep: Int
    let phase: Phase
    let time: TimeInterval
    let frameIndex: Int

    /// Compare the first and last reps with the most informative middle rep.
    /// In-between panels show half the observed travel through each phase.
    static func choose(lift: LiftKind, reps: [LiftRep], frames: [PoseFrame]) -> [FormReviewPanel] {
        guard let first = reps.first, let last = reps.last, !frames.isEmpty else { return [] }
        func rank(_ rep: LiftRep) -> (Int, Double, Int, Double) {
            (
                rep.feedback.count(where: { $0.level == .caution }),
                rep.midPressPause ?? 0,
                rep.feedback.count(where: { $0.level == .info }),
                rep.ascentSeconds
            )
        }
        var chosen: Set<Int> = [first.number, last.number]
        if reps.count > 2, let middle = reps.dropFirst().dropLast().max(by: { rank($0) < rank($1) }) {
            chosen.insert(middle.number)
        }
        var panels: [FormReviewPanel] = []
        var usedFrames = Set<Int>()
        for rep in reps where chosen.contains(rep.number) {
            var moments: [(Phase, TimeInterval)] = []
            if let start = rep.startTime, rep.bottomTime - start > 0.15 {
                moments.append((.top, start))
                moments.append((.descent, halfway(lift: lift, frames: frames, from: start, to: rep.bottomTime)))
            }
            moments.append((.bottom, rep.bottomTime))
            if rep.lockoutTime - rep.bottomTime > 0.15 {
                moments.append((.ascent, halfway(lift: lift, frames: frames, from: rep.bottomTime, to: rep.lockoutTime)))
            }
            moments.append((.lockout, rep.lockoutTime))
            // Preserve the landmarks if a sparse track maps two phases to one frame.
            let landmarkIndices = Set(moments.filter { $0.0 != .descent && $0.0 != .ascent }.compactMap {
                PoseFrame.nearestIndex(frames, to: $0.1)
            })
            for (phase, time) in moments {
                guard let index = PoseFrame.nearestIndex(frames, to: time),
                      abs(frames[index].time - time) < 0.3,
                      (phase != .descent && phase != .ascent) || !landmarkIndices.contains(index),
                      usedFrames.insert(index).inserted else { continue }
                panels.append(FormReviewPanel(number: panels.count + 1, rep: rep.number, phase: phase, time: frames[index].time, frameIndex: index))
            }
        }
        return panels
    }

    private static func halfway(lift: LiftKind, frames: [PoseFrame], from start: TimeInterval, to end: TimeInterval) -> TimeInterval {
        let midpoint = (start + end) / 2
        guard let first = PoseFrame.nearestIndex(frames, to: start),
              let last = PoseFrame.nearestIndex(frames, to: end), last - first > 1,
              abs(frames[first].time - start) < 0.3, abs(frames[last].time - end) < 0.3 else { return midpoint }
        let useTrackedMovement = frames[first].movement?.lift == lift && frames[last].movement?.lift == lift
        func height(_ frame: PoseFrame) -> Double? {
            if useTrackedMovement {
                guard let movement = frame.movement, movement.lift == lift else { return nil }
                return -Double(movement.imagePoint.y)
            }
            var pose = frame
            pose.movement = nil
            return lift.barHeight(in: pose)
        }
        guard let startHeight = height(frames[first]), let endHeight = height(frames[last]),
              abs(startHeight - endHeight) > 0.01 else { return midpoint }
        let target = (startHeight + endHeight) / 2
        let best = frames[(first + 1)..<last].compactMap { frame -> (time: Double, error: Double)? in
            guard start < frame.time, frame.time < end, let value = height(frame) else { return nil }
            return (frame.time, abs(value - target))
        }.min { ($0.error, abs($0.time - midpoint)) < ($1.error, abs($1.time - midpoint)) }
        guard let best, best.error <= abs(startHeight - endHeight) / 4 else { return midpoint }
        return best.time
    }

    var phaseTitle: String {
        switch phase {
        case .top: AppLanguage.text("Top")
        case .descent: AppLanguage.text("Down")
        case .bottom: AppLanguage.text("Bottom")
        case .ascent: AppLanguage.text("Up")
        case .lockout: AppLanguage.text("Lockout")
        }
    }

    var label: String {
        String(format: AppLanguage.text("Rep %d"), rep) + " · " + phaseTitle
    }
}

// MARK: - Measurements

enum FormReviewInput {
    /// The measurements the model reviews, as compact JSON. Keys are short but
    /// self-explanatory; the system prompt describes the shape.
    static func json(
        summary: LiftFormSummary,
        frames: [PoseFrame],
        panels: [FormReviewPanel],
        exerciseName: String,
        previous: [FormCheckRecord]
    ) -> String {
        func round(_ value: Double?, _ places: Double = 1) -> Double? {
            value.map { ($0 * pow(10, places)).rounded() / pow(10, places) }
        }
        func level(_ level: FormFeedback.Level) -> String {
            switch level {
            case .good: "good"
            case .info: "info"
            case .caution: "caution"
            }
        }
        func check(_ feedback: FormFeedback) -> [String: Any] {
            var item: [String: Any] = ["id": feedback.check.rawValue, "level": level(feedback.level)]
            if let value = round(feedback.value, 2) { item["value"] = value }
            if let side = feedback.side { item["side"] = side == .left ? "left" : "right" }
            return item
        }
        var measured = Set<String>()
        summary.reps.forEach { $0.feedback.forEach { measured.insert($0.check.rawValue) } }
        summary.tips.forEach { measured.insert($0.check.rawValue) }

        let view: String = switch summary.view {
        case .side: "side"
        case .front: "front"
        case .angled: "angled"
        case .unknown: "unclear"
        }
        let iso = ISO8601DateFormatter()
        var analysis: [String: Any] = [
            "lift": summary.lift.rawValue,
            "exercise": exerciseName,
            "cameraView": view,
            "checks": measured.sorted(),
            "units": "Projected 2D angles in degrees (knee/hip/elbow: 180 is straight). torsoLean: degrees from vertical. depth: hip height below the knee at the bottom in thigh lengths, ≥ 0 is below parallel. Times in seconds relative to the report clip.",
            "reps": summary.reps.map { rep -> [String: Any] in
                var item: [String: Any] = ["n": rep.number, "upS": round(rep.ascentSeconds, 2) ?? 0, "checks": rep.feedback.map(check)]
                if let start = round(rep.startTime, 2) { item["startS"] = start }
                if let bottom = round(rep.bottomTime, 2) { item["bottomS"] = bottom }
                if let lockout = round(rep.lockoutTime, 2) { item["lockoutS"] = lockout }
                if let down = round(rep.descentSeconds, 2) { item["downS"] = down }
                if let pause = round(rep.midPressPause, 2) { item["midPressPauseS"] = pause }
                if let angle = round(rep.bottomAngle) { item["bottomAngle"] = angle }
                if let depth = round(rep.depth, 2) { item["depth"] = depth }
                return item
            },
            "findings": summary.findings.map { finding -> [String: Any] in
                var item = check(finding.feedback)
                item["reps"] = finding.reps
                item["measuredReps"] = finding.measured
                return item
            },
            "setTips": summary.tips.map(check),
            "panels": panels.map { panel -> [String: Any] in
                let frame = frames[panel.frameIndex]
                var angles: [String: Double] = [:]
                if !summary.usesTrackedMovement {
                    if let knee = round(frame.kneeAngle) { angles["knee"] = knee }
                    if let hip = round(frame.hipAngle) { angles["hip"] = hip }
                    if let elbow = round(frame.elbowAngle) { angles["elbow"] = elbow }
                    if let lean = round(frame.torsoLean) { angles["torsoLean"] = lean }
                }
                return ["panel": panel.number, "rep": panel.rep, "phase": panel.phase.rawValue, "t": round(panel.time, 2) ?? 0, "angles": angles]
            },
            "previousChecks": previous.prefix(5).map { record -> [String: Any] in
                [
                    "date": iso.string(from: record.createdAt),
                    "reps": record.reps,
                    "findings": record.findings.map { ["id": $0.check, "level": level(FormFeedback.Level(rawValue: $0.level) ?? .good), "reps": $0.reps] },
                ]
            },
        ]
        if summary.usesTrackedMovement {
            analysis["trackingLimit"] = summary.lift == .bench
                ? "Counts and timing come from plate movement. This can include assisted presses. No joint measurements were made."
                : "Counts and timing come from the visible grip. No joint measurements were made."
        }
        if let down = round(summary.averageDescent, 2) { analysis["avgDownS"] = down }
        if let up = round(summary.averageAscent, 2) { analysis["avgUpS"] = up }
        let data = (try? JSONSerialization.data(withJSONObject: analysis, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    static func hash(_ json: String, language: String) -> String {
        SHA256.hash(data: Data((language + "\n" + json).utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// "en" or "uk", following the app's language.
    static var language: String {
        AppLanguage.locale.language.languageCode?.identifier == "uk" ? "uk" : "en"
    }
}

// MARK: - Contact sheet

enum FormReviewSheet {
    static let columns = 5
    static let panelSize = CGSize(width: 240, height: 300)
    static let gap: CGFloat = 6
    static let userColor = UIColor(red: 0.25, green: 0.6, blue: 1, alpha: 1)

    struct Still {
        let panel: FormReviewPanel
        let pose: PoseFrame
        /// The ideal-form reference for this moment, side-on videos only.
        let ghost: PoseFrame?
    }

    /// Renders the numbered stills into one JPEG-ready image. Reads the video
    /// frames when there's a video; live sets draw the skeleton on dark grey.
    static func render(_ stills: [Still], video: URL?, aspect: Double) async -> (image: UIImage, photographedPanels: [Int])? {
        guard !stills.isEmpty else { return nil }
        let images = await videoFrames(stills, video: video)
        let rows = Int((Double(stills.count) / Double(columns)).rounded(.up))
        let size = CGSize(
            width: CGFloat(columns) * panelSize.width + CGFloat(columns + 1) * gap,
            height: CGFloat(rows) * panelSize.height + CGFloat(rows + 1) * gap
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.08, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, still) in stills.enumerated() {
                let column = index % columns, row = index / columns
                let rect = CGRect(
                    x: gap + CGFloat(column) * (panelSize.width + gap),
                    y: gap + CGFloat(row) * (panelSize.height + gap),
                    width: panelSize.width, height: panelSize.height
                )
                drawPanel(still, image: images[index], aspect: aspect, in: rect, context: context.cgContext)
            }
        }
        let photographedPanels = stills.indices.compactMap { images[$0] == nil ? nil : stills[$0].panel.number }
        return (image, photographedPanels)
    }

    /// Each still on its own, cropped like a sheet panel but without its number
    /// and caption: the report's key frames, and what Coach is shown.
    static func renderStills(_ stills: [Still], video: URL?, aspect: Double, size: CGSize = CGSize(width: 480, height: 600)) async -> [UIImage] {
        guard !stills.isEmpty else { return [] }
        let images = await videoFrames(stills, video: video)
        guard !Task.isCancelled else { return [] }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return stills.indices.map { index in
            renderer.image { context in
                drawPanel(stills[index], image: images[index], aspect: aspect, in: CGRect(origin: .zero, size: size), context: context.cgContext, labels: false)
            }
        }
    }

    /// The video frame at each still, upright; nil for live sets or a frame that couldn't be read.
    private static func videoFrames(_ stills: [Still], video: URL?) async -> [CGImage?] {
        var images: [CGImage?] = Array(repeating: nil, count: stills.count)
        guard let video else { return images }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 60)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60)
        for (index, still) in stills.enumerated() {
            if Task.isCancelled { break }
            images[index] = try? await generator.image(at: CMTime(seconds: max(0, still.panel.time), preferredTimescale: 600)).image
        }
        return images
    }

    /// The part of the frame around the lifter (and the reference), padded and shaped like the panel.
    static func crop(for poses: [PoseFrame], aspect: Double) -> CGRect {
        // Work in true proportions: x × aspect, so a 1 × 1 box is square.
        let points = poses.flatMap { $0.joints.values.map { CGPoint(x: $0.x * aspect, y: $0.y) } }
        let full = CGRect(x: 0, y: 0, width: aspect, height: 1)
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return full }
        var box = CGRect(x: minX, y: minY, width: max(0.05, maxX - minX), height: max(0.05, maxY - minY))
        box = box.insetBy(dx: -box.width * 0.3 - 0.04, dy: -box.height * 0.18 - 0.04)
        let shape = panelSize.width / panelSize.height
        if box.width / box.height < shape {
            box = box.insetBy(dx: -(box.height * shape - box.width) / 2, dy: 0)
        } else {
            box = box.insetBy(dx: 0, dy: -(box.width / shape - box.height) / 2)
        }
        // Slide back inside the frame where possible.
        if box.width <= full.width { box.origin.x = min(max(box.minX, 0), full.width - box.width) }
        if box.height <= full.height { box.origin.y = min(max(box.minY, 0), full.height - box.height) }
        return box
    }

    private static func drawPanel(_ still: Still, image: CGImage?, aspect: Double, in rect: CGRect, context: CGContext, labels: Bool = true) {
        let box = crop(for: [still.pose] + (still.ghost.map { [$0] } ?? []), aspect: aspect)
        // Maps true-proportion frame coordinates into the panel.
        let scale = rect.width / box.width
        func place(_ point: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + (point.x * aspect - box.minX) * scale, y: rect.minY + (point.y - box.minY) * scale)
        }
        context.saveGState()
        context.clip(to: rect)
        // Key frames sit on black like the video; sheet panels stay grey to part them.
        (labels ? UIColor(white: 0.16, alpha: 1) : UIColor.black).setFill()
        context.fill(rect)
        if let image {
            // The whole frame, placed so the crop box fills the panel.
            let frameRect = CGRect(x: rect.minX - box.minX * scale, y: rect.minY - box.minY * scale, width: aspect * scale, height: scale)
            UIImage(cgImage: image).draw(in: frameRect)
        }
        // Lines keep their weight relative to the panel at any size.
        let weight = rect.width / panelSize.width
        if let ghost = still.ghost { drawSkeleton(ghost, color: UIColor.idealForm.withAlphaComponent(0.85), width: 3 * weight, dots: false, place: place, context: context) }
        drawSkeleton(still.pose, color: userColor, width: 3.5 * weight, dots: true, dot: 6 * weight, place: place, context: context)
        context.restoreGState()
        guard labels else { return }

        // Number, top left; rep and phase along the bottom.
        let number = "\(still.panel.number)" as NSString
        let numberFont = UIFont.systemFont(ofSize: 26, weight: .heavy)
        let numberSize = number.size(withAttributes: [.font: numberFont])
        let badge = CGRect(x: rect.minX + 6, y: rect.minY + 6, width: max(36, numberSize.width + 16), height: 36)
        UIColor.black.withAlphaComponent(0.72).setFill()
        UIBezierPath(roundedRect: badge, cornerRadius: 9).fill()
        number.draw(at: CGPoint(x: badge.midX - numberSize.width / 2, y: badge.midY - numberSize.height / 2), withAttributes: [.font: numberFont, .foregroundColor: UIColor.white])

        let caption = still.panel.label as NSString
        let captionFont = UIFont.systemFont(ofSize: 15, weight: .semibold)
        let strip = CGRect(x: rect.minX, y: rect.maxY - 26, width: rect.width, height: 26)
        UIColor.black.withAlphaComponent(0.62).setFill()
        context.fill(strip)
        caption.draw(at: CGPoint(x: strip.minX + 8, y: strip.minY + 4), withAttributes: [.font: captionFont, .foregroundColor: UIColor.white])
    }

    private static func drawSkeleton(_ frame: PoseFrame, color: UIColor, width: CGFloat, dots: Bool, dot: CGFloat = 6, place: (CGPoint) -> CGPoint, context: CGContext) {
        context.setLineCap(.round)
        context.setLineWidth(width)
        context.setStrokeColor(color.cgColor)
        for (a, b) in PoseJoint.bones {
            guard let p = frame.joints[a], let q = frame.joints[b] else { continue }
            context.move(to: place(p))
            context.addLine(to: place(q))
        }
        context.strokePath()
        guard dots else { return }
        context.setFillColor(UIColor.white.cgColor)
        for point in frame.joints.values {
            let center = place(point)
            context.fillEllipse(in: CGRect(x: center.x - dot / 2, y: center.y - dot / 2, width: dot, height: dot))
        }
    }
}

// MARK: - Request

enum FormLiftDecision {
    static let enabledKey = "FastGym.formLiftDecisionEnabled"
    static let consentKey = "FastGym.formLiftDecisionConsent"
    static let automaticConsentKey = "FastGym.formLiftDecisionAutomaticConsent"

    struct Response: Decodable {
        let lift: String?
    }

    static func sampleTimes(duration: TimeInterval, reps: [LiftRep] = []) -> [TimeInterval] {
        guard duration.isFinite, duration > 0 else { return [] }
        if let first = reps.first, let last = reps.last {
            let picks = reps.count > 2 ? [first, reps[reps.count / 2], last] : reps
            let times = picks.flatMap { [$0.bottomTime, $0.lockoutTime] }
                .filter { $0.isFinite && (0..<duration).contains($0) }
            let unique = Set(times).sorted()
            if unique.count >= 2 { return unique }
        }
        return (0..<6).map { duration * (Double($0) + 0.5) / 6 }
    }

    /// Shows working phases when the local analyzer found a set.
    static func detect(in url: URL, reps: [LiftRep] = [], store: GymStore) async throws -> LiftKind? {
        let task = Task.detached(priority: .userInitiated) { try await contactSheet(from: url, reps: reps) }
        let jpeg = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        try Task.checkCancellation()
        guard let jpeg else { return nil }
        let response: Response = try await store.featureAction("formReview:detectLift", args: [
            "sheetJpegBase64": jpeg.base64EncodedString(),
        ], slow: true)
        return response.lift.flatMap(LiftKind.init(rawValue:))
    }

    private static func contactSheet(from url: URL, reps: [LiftRep]) async throws -> Data? {
        let asset = AVURLAsset(url: url)
        let times = sampleTimes(duration: try await asset.load(.duration).seconds, reps: reps)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 560, height: 560)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 10)
        generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
        var frames: [CGImage] = []
        for time in times {
            try Task.checkCancellation()
            if let frame = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image {
                frames.append(frame)
            }
        }
        guard frames.count >= 2, let first = frames.first else { return nil }
        let scale = min(360.0 / Double(first.width), 420.0 / Double(first.height))
        let width = ceil(Double(first.width) * scale)
        let height = ceil(Double(first.height) * scale)
        let columns = first.height > first.width ? 3 : 2
        let rows = (frames.count + columns - 1) / columns
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: width * Double(columns), height: height * Double(rows))
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.jpegData(withCompressionQuality: 0.78) { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, frame) in frames.enumerated() {
                let rect = CGRect(x: Double(index % columns) * width, y: Double(index / columns) * height, width: width, height: height)
                UIImage(cgImage: frame).draw(in: AVMakeRect(aspectRatio: CGSize(width: frame.width, height: frame.height), insideRect: rect))
                let badge = CGRect(x: rect.minX + 5, y: rect.minY + 5, width: 26, height: 27)
                UIColor.black.withAlphaComponent(0.8).setFill()
                context.fill(badge)
                String(index + 1).draw(at: CGPoint(x: badge.minX + 8, y: badge.minY + 3), withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 17), .foregroundColor: UIColor.white,
                ])
            }
        }
    }
}

enum FormReviewRequest {
    struct ModelCatalog: Decodable {
        let defaultModel: String
        let models: [FastCoachModel]
    }

    /// Sends the measurements and contact sheet, and returns the review ready to keep.
    static func run(store: GymStore, analysisJSON: String, inputHash: String, sheet: UIImage, panels: [FormReviewPanel], photographedPanels: [Int], model: String?) async throws -> StoredFormReview {
        let language = FormReviewInput.language
        let jpeg = await Task.detached(priority: .userInitiated) { sheet.jpegData(compressionQuality: 0.72) }.value
        guard let jpeg else { throw ConvexError(message: AppLanguage.text("Couldn't prepare the stills.")) }
        var analysis = try JSONSerialization.jsonObject(with: Data(analysisJSON.utf8)) as? [String: Any] ?? [:]
        analysis["photographedPanels"] = photographedPanels
        let payload = try JSONSerialization.data(withJSONObject: analysis, options: [.sortedKeys])
        var args: [String: Any] = [
            "analysisJson": String(decoding: payload, as: UTF8.self),
            "sheetJpegBase64": jpeg.base64EncodedString(),
            "language": language,
        ]
        if let model { args["model"] = model }
        let response: FormReviewResponse = try await store.featureAction("formReview:review", args: args, slow: true)
        Analytics.track(.formReviewRun, properties: ["model": response.model])
        return StoredFormReview(
            review: response.review,
            model: response.model,
            promptVersion: response.promptVersion,
            language: language,
            inputHash: inputHash,
            createdAt: Date(),
            panelTimes: panels.map(\.time)
        )
    }

    /// "anthropic/claude-haiku-5.5" → "Claude Haiku 5.5".
    static func modelName(_ id: String) -> String {
        let base = id.split(separator: "/").last.map(String.init) ?? id
        return base.split(separator: ":")[0].split(separator: "-").map { word in
            word.first.map { $0.isLetter ? $0.uppercased() + word.dropFirst() : String(word) } ?? String(word)
        }.joined(separator: " ")
    }
}

// MARK: - Saved with the check

extension LiftFormHistory {
    nonisolated func reviewURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("review.json") }
    nonisolated func reviewSheetURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("review-stills.jpg") }

    func review(for id: UUID) -> StoredFormReview? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: reviewURL(id))).flatMap { try? decoder.decode(StoredFormReview.self, from: $0) }
    }

    func saveReview(_ review: StoredFormReview, sheet: UIImage?, for id: UUID) {
        guard record(id) != nil else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
        if let data = try? encoder.encode(review) { try? data.write(to: reviewURL(id), options: .atomic) }
        if let data = sheet?.jpegData(compressionQuality: 0.8) { try? data.write(to: reviewSheetURL(id), options: .atomic) }
    }

    func reviewSheet(for id: UUID) -> UIImage? {
        UIImage(contentsOfFile: reviewSheetURL(id).path)
    }
}

// MARK: - Card

/// The report's "Coach review" card.
final class FormReviewCardView: UIStackView {
    enum State {
        case working(sheet: UIImage?, stills: Int)
        case done(StoredFormReview, stale: Bool)
        case failed(String)
    }

    var onReview: (() -> Void)?
    var onShowStills: (() -> Void)?
    var onSeekRep: ((Int) -> Void)?
    var onSeekPanel: ((Int) -> Void)?

    init(state: State) {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 12
        isLayoutMarginsRelativeArrangement = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18)
        backgroundColor = Theme.surface
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
        render(state)
    }

    required init(coder: NSCoder) { fatalError() }

    private func render(_ state: State) {
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        let title = LiftFormUI.sectionTitle(AppLanguage.text("Coach review"))
        let icon = UIImageView(image: UIImage(systemName: "sparkles"))
        icon.tintColor = Theme.accent
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .headline)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [icon, title, UIView()])
        header.spacing = 8
        header.alignment = .center
        addArrangedSubview(header)

        switch state {
        case let .working(sheet, stills):
            if let sheet { addArrangedSubview(stillsPreview(sheet, pulsing: true)) }
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            let label = LiftFormUI.footnote(String(format: AppLanguage.text("Reviewing %d stills and your measurements…"), stills))
            let row = UIStackView(arrangedSubviews: [spinner, label])
            row.spacing = 10
            row.alignment = .center
            addArrangedSubview(row)
        case let .failed(message):
            addArrangedSubview(LiftFormUI.footnote(message, color: .systemOrange))
            addArrangedSubview(button(AppLanguage.text("Try again"), symbol: "arrow.clockwise", prominent: false) { [weak self] in self?.onReview?() })
        case let .done(stored, stale):
            renderReview(stored, stale: stale, header: header)
        }
    }

    private func renderReview(_ stored: StoredFormReview, stale: Bool, header: UIStackView) {
        let review = stored.review
        header.addArrangedSubview(verdictChip(review.verdict))

        let headline = UILabel()
        headline.text = review.headline
        headline.font = .preferredFont(forTextStyle: .title3).withWeight(.semibold)
        headline.adjustsFontForContentSizeCategory = true
        headline.numberOfLines = 0
        addArrangedSubview(headline)

        for (index, cue) in review.cues.enumerated() {
            addArrangedSubview(cueRow(cue, number: index + 1))
        }

        if !review.visual.isEmpty {
            let title = LiftFormUI.footnote(AppLanguage.text("From the stills"), color: .secondaryLabel)
            title.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
            addArrangedSubview(title)
            setCustomSpacing(6, after: title)
            for item in review.visual {
                let row = UIButton(type: .system)
                var config = UIButton.Configuration.plain()
                config.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0)
                config.attributedTitle = AttributedString(item.note, attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: .subheadline), .foregroundColor: UIColor.label]))
                config.image = UIImage(systemName: "\(min(50, item.panel)).square.fill")
                config.imagePadding = 8
                config.baseForegroundColor = Theme.accent
                config.titleAlignment = .leading
                row.configuration = config
                row.contentHorizontalAlignment = .leading
                row.titleLabel?.numberOfLines = 0
                row.accessibilityLabel = String(format: AppLanguage.text("Still %d: %@"), item.panel, item.note)
                row.accessibilityHint = AppLanguage.text("Shows this moment in the replay.")
                row.addAction(UIAction { [weak self] _ in self?.onSeekPanel?(item.panel) }, for: .touchUpInside)
                addArrangedSubview(row)
                setCustomSpacing(4, after: row)
            }
        }

        if let trend = review.trend, !trend.isEmpty {
            let icon = UIImageView(image: UIImage(systemName: "chart.line.uptrend.xyaxis"))
            icon.tintColor = .secondaryLabel
            icon.setContentHuggingPriority(.required, for: .horizontal)
            let row = UIStackView(arrangedSubviews: [icon, LiftFormUI.footnote(trend, color: .label)])
            row.spacing = 8
            row.alignment = .firstBaseline
            addArrangedSubview(row)
        }

        var notes = review.limits
        if review.confidence == .low { notes.insert(AppLanguage.text("The coach wasn't sure about this one; check the video yourself."), at: 0) }
        if !notes.isEmpty { addArrangedSubview(LiftFormUI.footnote(notes.joined(separator: " "), color: .tertiaryLabel)) }
        if stale {
            addArrangedSubview(LiftFormUI.footnote(AppLanguage.text("The measurements changed since this review."), color: .systemOrange))
        }

        let byline = LiftFormUI.footnote(
            FormReviewRequest.modelName(stored.model) + " · " + FormCheckRecord.dateTitle(stored.createdAt),
            color: .tertiaryLabel
        )
        let stills = button(AppLanguage.text("Stills"), symbol: "square.grid.3x3", prominent: false, small: true) { [weak self] in self?.onShowStills?() }
        let again = button(AppLanguage.text("Review again"), symbol: "arrow.clockwise", prominent: stale, small: true) { [weak self] in self?.onReview?() }
        let actions = UIStackView(arrangedSubviews: [stills, again, UIView()])
        actions.spacing = 8
        addArrangedSubview(byline)
        setCustomSpacing(8, after: byline)
        addArrangedSubview(actions)
    }

    private func cueRow(_ cue: FormReview.Cue, number: Int) -> UIView {
        let badge = UILabel()
        badge.text = "\(number)"
        badge.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        badge.textAlignment = .center
        badge.textColor = .white
        badge.backgroundColor = Theme.accent
        badge.layer.cornerRadius = 11
        badge.clipsToBounds = true
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([badge.widthAnchor.constraint(equalToConstant: 22), badge.heightAnchor.constraint(equalToConstant: 22)])

        let title = UILabel()
        title.text = cue.title
        title.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        let detail = LiftFormUI.footnote(cue.detail)
        detail.font = .preferredFont(forTextStyle: .subheadline)
        let text = UIStackView(arrangedSubviews: [title, detail])
        text.axis = .vertical
        text.spacing = 3

        // Jump to the reps and stills the cue is about.
        let links = UIStackView()
        links.spacing = 6
        // At most three chips so the row fits: three or more reps become one "Reps 1–4".
        if let first = cue.reps.first, let last = cue.reps.last, cue.reps.count > 2 {
            links.addArrangedSubview(chip(String(format: AppLanguage.text("Reps %d–%d"), first, last), symbol: "play.fill") { [weak self] in self?.onSeekRep?(first) })
        } else {
            for rep in cue.reps {
                links.addArrangedSubview(chip(String(format: AppLanguage.text("Rep %d"), rep), symbol: "play.fill") { [weak self] in self?.onSeekRep?(rep) })
            }
        }
        for panel in cue.panels.prefix(3 - links.arrangedSubviews.count) {
            links.addArrangedSubview(chip(String(format: AppLanguage.text("Still %d"), panel), symbol: "photo") { [weak self] in self?.onSeekPanel?(panel) })
        }
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            links.axis = .vertical
            links.alignment = .leading
        }
        if !links.arrangedSubviews.isEmpty {
            links.addArrangedSubview(UIView())
            text.addArrangedSubview(links)
            text.setCustomSpacing(8, after: detail)
        }

        let badgeColumn = UIStackView(arrangedSubviews: [badge, UIView()])
        badgeColumn.axis = .vertical
        let row = UIStackView(arrangedSubviews: [badgeColumn, text])
        row.spacing = 12
        row.alignment = .top
        return row
    }

    private func chip(_ title: String, symbol: String, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.tinted()
        config.cornerStyle = .capsule
        config.baseForegroundColor = Theme.accent
        config.baseBackgroundColor = Theme.accent
        config.image = UIImage(systemName: symbol)
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)
        config.imagePadding = 4
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
        config.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)]))
        let button = UIButton(configuration: config)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    private func button(_ title: String, symbol: String, prominent: Bool, small: Bool = false, action: @escaping () -> Void) -> UIButton {
        var config: UIButton.Configuration = prominent ? .filled() : .tinted()
        config.cornerStyle = small ? .capsule : .large
        config.baseBackgroundColor = Theme.accent
        config.baseForegroundColor = prominent ? .white : Theme.accent
        config.image = UIImage(systemName: symbol)
        config.imagePadding = 6
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: small ? .footnote : .body)
        config.contentInsets = small
            ? NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
            : NSDirectionalEdgeInsets(top: 13, leading: 16, bottom: 13, trailing: 16)
        config.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: small ? .footnote : .body).withWeight(.semibold)]))
        let button = UIButton(configuration: config)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        if small { button.setContentHuggingPriority(.required, for: .horizontal) }
        return button
    }

    private func verdictChip(_ verdict: FormReview.Verdict) -> UIView {
        let (text, color): (String, UIColor) = switch verdict {
        case .solid: (AppLanguage.text("Solid set"), .systemGreen)
        case .minor: (AppLanguage.text("Small fixes"), .systemBlue)
        case .needsWork: (AppLanguage.text("Needs work"), .systemOrange)
        case .unclear: (AppLanguage.text("Hard to tell"), .secondaryLabel)
        }
        let label = PaddedLabel(insets: UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8))
        label.text = text
        label.font = .preferredFont(forTextStyle: .caption1).withWeight(.bold)
        label.textColor = color
        label.backgroundColor = color.withAlphaComponent(0.14)
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        return label
    }

    private func stillsPreview(_ sheet: UIImage, pulsing: Bool) -> UIView {
        let image = UIImageView(image: sheet)
        image.contentMode = .scaleAspectFit
        image.layer.cornerRadius = 12
        image.layer.cornerCurve = .continuous
        image.clipsToBounds = true
        image.backgroundColor = .black
        let ratio = sheet.size.height / max(1, sheet.size.width)
        image.heightAnchor.constraint(equalTo: image.widthAnchor, multiplier: ratio).isActive = true
        image.isAccessibilityElement = true
        image.accessibilityLabel = AppLanguage.text("Stills sent for review")
        if pulsing, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.9, delay: 0, options: [.autoreverse, .repeat, .allowUserInteraction, .curveEaseInOut]) {
                image.alpha = 0.55
            }
        }
        return image
    }
}

// MARK: - Stills viewer

/// The contact sheet that was sent, full screen and zoomable.
final class FormReviewStillsViewController: UIViewController, UIScrollViewDelegate {
    private let image: UIImage
    private let scroll = UIScrollView()
    private let imageView = UIImageView()

    init(image: UIImage) {
        self.image = image
        super.init(nibName: nil, bundle: nil)
        title = AppLanguage.text("Stills sent for review")
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        scroll.delegate = self
        scroll.maximumZoomScale = 4
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        imageView.image = image
        imageView.contentMode = .scaleAspectFit
        scroll.addSubview(imageView)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard scroll.zoomScale == 1 else { return }
        imageView.frame = CGRect(origin: .zero, size: scroll.bounds.size)
        scroll.contentSize = scroll.bounds.size
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @objc private func toggleZoom(_ gesture: UITapGestureRecognizer) {
        if scroll.zoomScale > 1 {
            scroll.setZoomScale(1, animated: true)
        } else {
            let point = gesture.location(in: imageView)
            scroll.zoom(to: CGRect(x: point.x - 60, y: point.y - 80, width: 120, height: 160), animated: true)
        }
    }
}
