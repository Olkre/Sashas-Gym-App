import Foundation

struct WorkoutImportPreview: Decodable {
    struct Workout: Decodable {
        struct Exercise: Decodable {
            let name: String
            let match: String?
        }
        let title: String
        let startedAt: Double
        let setCount: Int
        let duplicate: Bool
        let exercises: [Exercise]
        let payload: String?

        var date: Date { Date(timeIntervalSince1970: startedAt / 1000) }
    }

    let unit: String
    let workouts: [Workout]
}
