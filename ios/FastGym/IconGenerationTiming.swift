import Foundation

/// An estimate from this account's successful jobs, never a claim of server progress.
struct IconGenerationTiming: Decodable {
    var sampleCount: Int
    var medianDurationMs: Double?

    func fraction(elapsed: TimeInterval) -> Float? {
        guard sampleCount > 0, let milliseconds = medianDurationMs,
              milliseconds.isFinite, milliseconds > 0 else { return nil }
        return Float(min(0.95, max(0, elapsed) / (milliseconds / 1000)))
    }

    func caption(elapsed: TimeInterval) -> String {
        guard fraction(elapsed: elapsed) != nil, let milliseconds = medianDurationMs else {
            return "\(Int(max(0, elapsed)))s elapsed · Learning generation times"
        }
        let remaining = max(0, Int(ceil(milliseconds / 1000 - elapsed)))
        let timing = remaining > 0 ? "About \(remaining)s remaining" : "Taking longer than usual"
        return "\(timing) · Estimated from \(sampleCount) previous \(sampleCount == 1 ? "generation" : "generations")"
    }
}
