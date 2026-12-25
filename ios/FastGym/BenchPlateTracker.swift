import CoreImage
import Foundation
import ImageIO

/// Tracks a visible plate on an occluded bench press. Body joints are kept
/// out of this fallback, so bar motion can time the set but can't score form.
final class BenchPlateTracker {
    private struct Plate {
        let center: CGPoint
        let radius: Double
    }

    private struct Track {
        var last: Plate
        var frames: [PoseFrame]
    }

    private let aspect: Double
    private var active: [Track] = []
    private var best: (frames: [PoseFrame], reps: Int)?
    private let maximumGap = 0.32

    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpaceCreateDeviceGray()

    init(aspect: Double) {
        self.aspect = aspect
    }

    func add(_ buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation, time: TimeInterval) {
        var ended: [Track] = []
        active.removeAll { track in
            guard let last = track.frames.last, time - last.time > maximumGap else { return false }
            ended.append(track)
            return true
        }
        ended.forEach(consider)

        let plates = plates(in: buffer, orientation: orientation)
        var matches: [(track: Int, plate: Int, cost: Double)] = []
        for (index, track) in active.enumerated() {
            guard let last = track.frames.last else { continue }
            let previous = track.last
            for (candidate, plate) in plates.enumerated() {
                let radiusChange = abs(plate.radius - previous.radius)
                let movement = hypot((plate.center.x - previous.center.x) * aspect, plate.center.y - previous.center.y)
                let limit = min(previous.radius, 0.025 + (time - last.time) * 0.35)
                if movement <= limit, radiusChange <= max(0.016, previous.radius * 0.3) {
                    matches.append((index, candidate, movement + radiusChange * 0.6))
                }
            }
        }

        var matchedTracks = Set<Int>()
        var matchedPlates = Set<Int>()
        for match in matches.sorted(by: { $0.cost < $1.cost }) {
            guard !matchedTracks.contains(match.track), !matchedPlates.contains(match.plate) else { continue }
            matchedTracks.insert(match.track)
            matchedPlates.insert(match.plate)
            let plate = plates[match.plate]
            active[match.track].last = plate
            active[match.track].frames.append(PoseFrame(time: time, aspect: aspect, joints: [:], movement: .init(lift: .bench, imagePoint: plate.center)))
        }
        for (index, plate) in plates.enumerated() where !matchedPlates.contains(index) {
            let frame = PoseFrame(time: time, aspect: aspect, joints: [:], movement: .init(lift: .bench, imagePoint: plate.center))
            active.append(Track(last: plate, frames: [frame]))
        }
    }

    func setFrames() -> [PoseFrame]? {
        active.forEach(consider)
        return best?.frames
    }

    private func consider(_ track: Track) {
        // Require a sustained run of repeated press cycles. A stationary
        // plate or an isolated circle moving through the frame isn't a set.
        guard track.frames.count >= 20 else { return }
        let analysis = LiftFormAnalyzer.analyze(track.frames, lift: .bench)
        let reps = analysis.analyzer.finish().reps
        guard reps.count >= 2, reps.count > (best?.reps ?? 0) else { return }
        guard reps.allSatisfy({ rep in
            guard let bottom = PoseFrame.nearestIndex(track.frames, to: rep.bottomTime),
                  let top = PoseFrame.nearestIndex(track.frames, to: rep.lockoutTime),
                  let low = track.frames[bottom].movement?.imagePoint, let high = track.frames[top].movement?.imagePoint else { return false }
            return low.y - high.y > abs(high.x - low.x) * aspect
        }) else { return }
        best = (track.frames, reps.count)
    }

    private func plates(in buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> [Plate] {
        let image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
        let extent = image.extent
        let scale = 240 / max(extent.width, extent.height)
        let width = Int(extent.width * scale), height = Int(extent.height * scale)
        guard min(width, height) >= 40 else { return [] }
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { bytes in
            context.render(scaled, toBitmap: bytes.baseAddress!, rowBytes: width,
                           bounds: CGRect(x: 0, y: 0, width: width, height: height),
                           format: .L8, colorSpace: colorSpace)
        }
        return Self.circles(pixels, width: width, height: height)
    }

    private static func circles(_ pixels: [UInt8], width: Int, height: Int) -> [Plate] {
        let pitch = width * height
        let minRadius = max(5, Int(Double(min(width, height)) * 0.065))
        let maxRadius = Int(Double(min(width, height)) * 0.28)
        // Gradient directions vote for a circle center at each plausible radius.
        var best = [UInt8](repeating: 0, count: pitch)
        var radii = [UInt8](repeating: 0, count: pitch)
        var votes = [UInt8](repeating: 0, count: pitch)
        var edges: [(x: Int, y: Int, dx: Double, dy: Double)] = []
        for y in 1..<height - 1 {
            for x in 1..<width - 1 {
                let i = y * width + x
                let dx = Int(pixels[i + 1]) - Int(pixels[i - 1])
                let dy = Int(pixels[i + width]) - Int(pixels[i - width])
                let strength = dx * dx + dy * dy
                guard strength >= 22 * 22 else { continue }
                let magnitude = sqrt(Double(strength))
                edges.append((x, y, Double(dx) / magnitude, Double(dy) / magnitude))
            }
        }
        for radius in stride(from: minRadius, through: maxRadius, by: 2) {
            _ = votes.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) }
            for edge in edges {
                let dx = Int((edge.dx * Double(radius)).rounded())
                let dy = Int((edge.dy * Double(radius)).rounded())
                let x1 = edge.x + dx, y1 = edge.y + dy
                let x2 = edge.x - dx, y2 = edge.y - dy
                if x1 >= radius && x1 < width - radius && y1 >= radius && y1 < height - radius {
                    let index = y1 * width + x1
                    if votes[index] < .max { votes[index] += 1 }
                }
                if x2 >= radius && x2 < width - radius && y2 >= radius && y2 < height - radius {
                    let index = y2 * width + x2
                    if votes[index] < .max { votes[index] += 1 }
                }
            }
            for y in radius..<(height - radius) {
                for x in radius..<(width - radius) {
                    let i = y * width + x
                    let score = Int(votes[i]) * 2 + Int(votes[i - 1]) + Int(votes[i + 1]) +
                        Int(votes[i - width]) + Int(votes[i + width])
                    if score > best[i] {
                        best[i] = UInt8(clamping: score)
                        radii[i] = UInt8(radius)
                    }
                }
            }
        }
        var candidates: [Plate] = []
        for _ in 0..<8 {
            guard let score = best.max(), score >= 38, let i = best.firstIndex(of: score) else { break }
            let x = i % width, y = i / width, r = Int(radii[i])
            candidates.append(Plate(center: CGPoint(x: Double(x) / Double(width), y: Double(y) / Double(height)),
                                    radius: Double(r) / Double(height)))
            let suppression = max(5, r / 2)
            for py in max(0, y - suppression)...min(height - 1, y + suppression) {
                for px in max(0, x - suppression)...min(width - 1, x + suppression) {
                    best[py * width + px] = 0
                }
            }
        }
        return candidates
    }
}
