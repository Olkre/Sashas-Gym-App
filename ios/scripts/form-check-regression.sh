#!/bin/bash
# Run the actual Vision pipeline on macOS because the simulator lacks body pose.
set -euo pipefail

ios_dir=$(cd "$(dirname "$0")/.." && pwd)
fixtures="$ios_dir/FastGymTests/Fixtures/FormCheck"
for clip in IMG_5502 IMG_5688 IMG_5720; do
    if [ ! -f "$fixtures/$clip.mp4" ]; then
        echo "Missing optional private form-check fixtures. See ios/README.md." >&2
        exit 1
    fi
done
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/FormCheckRegression.swift" <<'SWIFT'
import Foundation

enum AppLanguage {
    static func text(_ value: String) -> String { value }
}

@main
enum FormCheckRegression {
    struct Fixture: Sendable {
        let filename: String
        let lift: LiftKind
        let bottoms: [TimeInterval]
        let expectedStart: ClosedRange<TimeInterval>
        let expectedEnd: ClosedRange<TimeInterval>
    }

    static func main() async {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        // Phase times and boundaries were annotated from the recordings.
        let fixtures = [
            Fixture(filename: "IMG_5502", lift: .squat, bottoms: [3.5, 6.6, 10.4, 14.8, 19.9, 25.7],
                    expectedStart: 0.5...1.8, expectedEnd: 28...30),
            Fixture(filename: "IMG_5688", lift: .deadlift, bottoms: [34.9, 38.4, 41.5, 44.5],
                    expectedStart: 33.5...35, expectedEnd: 47...48),
            // Four unassisted presses and a final assisted finish.
            Fixture(filename: "IMG_5720", lift: .bench, bottoms: [37.2, 40.1, 43.3, 47.7, 52.8],
                    expectedStart: 34...36.5, expectedEnd: 57.5...60),
        ]
        do {
            for fixture in fixtures { print(try await check(fixture, directory: directory)) }
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    static func check(_ fixture: Fixture, directory: URL) async throws -> String {
        let video = directory.appendingPathComponent(fixture.filename + ".mp4")
        let source = try await LiftFormVideo.detectPoses(in: video, lift: fixture.lift) { _ in }
        let analysis = LiftFormAnalyzer.analyze(source.frames, lift: fixture.lift, recording: 0...source.duration)
        let summary = analysis.analyzer.finish()
        let name = fixture.filename
        try require(LiftKind.detect(in: source.frames) == fixture.lift, "\(name): wrong lift")
        try require(summary.reps.count == fixture.bottoms.count, "\(name): expected \(fixture.bottoms.count) cycles, found bottoms \(summary.reps.map(\.bottomTime))")
        for (rep, time) in zip(summary.reps, fixture.bottoms) {
            try require(abs(rep.bottomTime - time) < 0.65, "\(name): unexpected bottom on rep \(rep.number): \(rep.bottomTime)")
        }
        try require(summary.findings.isEmpty, "\(name): these views should not be graded")
        guard let range = analysis.setRange,
              fixture.expectedStart.contains(range.lowerBound), fixture.expectedEnd.contains(range.upperBound) else {
            throw Failure(message: "\(name): unexpected set range \(String(describing: analysis.setRange))")
        }
        if fixture.lift == .bench {
            try require(summary.reps.dropLast().allSatisfy { $0.midPressPause == nil }, "Bench: unexpected pause before the final press")
            try require((summary.reps.last?.midPressPause ?? 0) >= 2, "Bench: the last press stalled")
        }

        // Saved video and poses start at zero at the trim boundary.
        let saved = source.frames.filter { range.contains($0.time) }.map { frame in
            var shifted = frame
            shifted.time -= range.lowerBound
            return shifted
        }
        let reopened = LiftFormAnalyzer.analyze(saved, lift: fixture.lift, recording: 0...(range.upperBound - range.lowerBound)).analyzer.finish()
        try require(reopened.reps.count == summary.reps.count, "\(name): reopened clip lost a rep")
        let pause = summary.reps.last?.midPressPause.map { String(format: ", final pause %.1f s", $0) } ?? ""
        return "\(name): \(fixture.lift.rawValue), \(summary.reps.count) cycles, \(range) s\(pause)"
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func require(_ matches: Bool, _ message: String) throws {
        if !matches { throw Failure(message: message) }
    }
}
SWIFT

xcrun --sdk macosx swiftc -O -suppress-warnings \
    "$ios_dir/FastGym/LiftFormAnalysis.swift" \
    "$ios_dir/FastGym/LiftFormCapture.swift" \
    "$ios_dir/FastGym/LiftFormIdeal.swift" \
    "$ios_dir/FastGym/BenchPlateTracker.swift" \
    "$scratch/FormCheckRegression.swift" -o "$scratch/form-check-regression"

"$scratch/form-check-regression" "$ios_dir/FastGymTests/Fixtures/FormCheck"
