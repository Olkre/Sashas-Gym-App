import Foundation

/// Keeps transient backend diagnostics out of the customer-facing UI while
/// retaining enough detail in `ConvexClientError` for debugging.
enum ConvexRequestErrorPolicy {
    static let queryAttemptCount = 3

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }

    static func shouldRetryQuery(attempt: Int, statusCode: Int?, message: String?) -> Bool {
        attempt < queryAttemptCount - 1 && isTransient(statusCode: statusCode, message: message)
    }

    static func retryDelayNanoseconds(after attempt: Int) -> UInt64 {
        // Short, bounded backoff keeps ordinary screen loads feeling immediate.
        switch attempt {
        case 0: 250_000_000
        default: 750_000_000
        }
    }

    static func userMessage(statusCode: Int?, message: String?) -> String {
        if isTransient(statusCode: statusCode, message: message) {
            return "Our service is temporarily unavailable. Please try again."
        }

        if statusCode == 401 || statusCode == 403 {
            return "Your session has expired. Please sign in again."
        }

        let trimmedMessage = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmedMessage.isEmpty
            ? "We couldn’t complete that request. Please try again."
            : trimmedMessage.components(separatedBy: .newlines).first ?? "We couldn’t complete that request. Please try again."
    }

    static func isTransient(statusCode: Int?, message: String?) -> Bool {
        if let statusCode, statusCode == 408 || statusCode == 429 || (500...599).contains(statusCode) {
            return true
        }

        let normalizedMessage = message?.lowercased() ?? ""
        return normalizedMessage.contains("server error") ||
            normalizedMessage.contains("request id") ||
            normalizedMessage.contains("temporarily unavailable") ||
            normalizedMessage.contains("timed out") ||
            normalizedMessage.contains("network connection") ||
            normalizedMessage.contains("internet connection") ||
            normalizedMessage.contains("cannot connect")
    }
}
