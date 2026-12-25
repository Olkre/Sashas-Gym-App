import Foundation

extension ConvexClient {
    /// History decoding includes parsing each session date; keep it off the UI actor.
    func exerciseProgress(exerciseID: String, authToken: String,
                          offset: Int = 0, limit: Int = 30) async throws -> ExerciseProgressResponse? {
        try await query(
            path: "sessions:getExerciseProgress",
            args: ExerciseProgressPageArgs(exerciseId: exerciseID, historyOffset: offset, historyLimit: limit),
            authToken: authToken,
            as: ExerciseProgressResponse?.self,
            decode: { data in
                try await Task.detached(priority: .utility) {
                    try JSONDecoder().decode(ConvexFunctionResponse<ExerciseProgressResponse?>.self, from: data)
                }.value
            }
        )
    }
}
