import Foundation

@main
struct ConvexRequestErrorPolicyRegression {
    static func main() {
        var failures = 0

        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard !condition() else { return }
            failures += 1
            print("FAIL: \(message)")
        }

        let serverError = "Server Error: request ID abc-123"
        expect(
            ConvexRequestErrorPolicy.userMessage(statusCode: 500, message: serverError) == "Our service is temporarily unavailable. Please try again.",
            "server diagnostics must not reach the UI"
        )
        expect(
            ConvexRequestErrorPolicy.shouldRetryQuery(attempt: 0, statusCode: 500, message: serverError),
            "the first transient query failure should retry"
        )
        expect(
            ConvexRequestErrorPolicy.shouldRetryQuery(attempt: 1, statusCode: 560, message: serverError),
            "the second transient query failure should retry"
        )
        expect(
            !ConvexRequestErrorPolicy.shouldRetryQuery(attempt: 2, statusCode: 500, message: serverError),
            "retrying must remain bounded"
        )
        expect(
            !ConvexRequestErrorPolicy.shouldRetryQuery(attempt: 0, statusCode: 401, message: "Unauthenticated"),
            "authentication failures must not retry"
        )
        expect(
            ConvexRequestErrorPolicy.userMessage(statusCode: 401, message: "Unauthorized") == "Your session has expired. Please sign in again.",
            "authentication failures should have a useful message"
        )

        guard failures == 0 else { exit(1) }
        print("Convex request error policy regression passed.")
    }
}
