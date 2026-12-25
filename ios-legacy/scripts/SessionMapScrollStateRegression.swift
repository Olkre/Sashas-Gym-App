import Foundation

@main
struct SessionMapScrollStateRegression {
    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() {
        expect(
            SessionMapScrollState.isCompact(offset: 112, hasReachedCompactRest: true),
            "the resting offset should keep the map compact"
        )
        expect(
            !SessionMapScrollState.isCompact(offset: 60, hasReachedCompactRest: true),
            "an upward scroll toward the top should expand the map before snapping"
        )
        expect(
            SessionMapScrollState.snapDestination(offset: 60) == .expandedTop,
            "the upper half of the reveal range should snap to the expanded top"
        )

        print("Session map scroll-state regression passed")
    }
}
