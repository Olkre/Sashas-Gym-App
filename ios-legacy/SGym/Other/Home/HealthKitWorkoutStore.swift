import HealthKit

@MainActor
enum HealthKitWorkoutStore {
    private static let healthStore = HKHealthStore()
    private static let syncVersion = 4

    struct PastWorkoutSaveSummary {
        let saved: Int
        let updated: Int
        let skipped: Int
        let failed: Int
    }

    static func requestWorkoutAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthKitError.unavailable
        }

        let workoutType = HKObjectType.workoutType()
        try await healthStore.requestAuthorization(
            toShare: Set<HKSampleType>([workoutType]),
            read: Set<HKObjectType>([workoutType])
        )
    }

    static func saveStrengthWorkout(
        sessionID: String,
        startedAt: Date,
        endedAt: Date,
        workoutExercises: [WorkoutExercise]
    ) async throws {
        guard HKHealthStore.isHealthDataAvailable(), endedAt > startedAt else {
            return
        }

        try await requestWorkoutAuthorization()
        try await saveAuthorizedStrengthWorkout(
            sessionID: sessionID,
            startedAt: startedAt,
            endedAt: endedAt,
            workoutExercises: workoutExercises
        )
    }

    static func savePastWorkouts(_ sessions: [RecentSession]) async throws -> PastWorkoutSaveSummary {
        try await requestWorkoutAuthorization()

        let validSessions = sessions.compactMap { session -> (session: RecentSession, endedAt: Date)? in
            guard let endedAt = validWorkoutEndDate(for: session) else { return nil }
            return (session, endedAt)
        }
        let existingSessionIDs = try await existingWorkoutSessionIDs(
            matching: validSessions.map { $0.session.id }
        )

        var saved = 0
        var updated = 0
        var skipped = 0
        var failed = 0
        for session in sessions {
            guard let endedAt = validWorkoutEndDate(for: session) else {
                skipped += 1
                continue
            }

            do {
                try await saveAuthorizedStrengthWorkout(
                    sessionID: session.id,
                    startedAt: session.startedAtDate,
                    endedAt: endedAt,
                    workoutExercises: session.workoutExercises
                )
                if existingSessionIDs.contains(session.id) {
                    updated += 1
                } else {
                    saved += 1
                }
            } catch {
                failed += 1
            }
        }
        return PastWorkoutSaveSummary(saved: saved, updated: updated, skipped: skipped, failed: failed)
    }

    static func saveablePastWorkoutCount(_ sessions: [RecentSession]) -> Int {
        sessions.reduce(0) { count, session in
            count + (validWorkoutEndDate(for: session) == nil ? 0 : 1)
        }
    }

    private static func validWorkoutEndDate(for session: RecentSession) -> Date? {
        guard session.status == "completed",
              let endedAt = session.endedAtDate ?? session.duration.map({ session.startedAtDate.addingTimeInterval($0) }),
              endedAt > session.startedAtDate else {
            return nil
        }
        return endedAt
    }

    private static func existingWorkoutSessionIDs(matching sessionIDs: [String]) async throws -> Set<String> {
        guard !sessionIDs.isEmpty else { return [] }
        let workoutType = HKObjectType.workoutType()
        let sessionIDPredicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeySyncIdentifier,
            allowedValues: sessionIDs.map { $0 as Any }
        )
        let sourcePredicate = HKQuery.predicateForObjects(from: HKSource.default())
        let predicate = NSCompoundPredicate(
            andPredicateWithSubpredicates: [sessionIDPredicate, sourcePredicate]
        )

        let workouts: [HKWorkout] = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HKWorkout], Error>) in
            let query = HKSampleQuery(
                sampleType: workoutType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: samples as? [HKWorkout] ?? [])
                }
            }
            healthStore.execute(query)
        }

        return Set(workouts.compactMap { $0.metadata?[HKMetadataKeySyncIdentifier] as? String })
    }

    private static func saveAuthorizedStrengthWorkout(
        sessionID: String,
        startedAt: Date,
        endedAt: Date,
        workoutExercises: [WorkoutExercise]
    ) async throws {
        guard endedAt > startedAt else { return }

        let details = WorkoutDetails(workoutExercises: workoutExercises)
        let detailsData = try JSONEncoder().encode(details)
        let detailsJSON = String(decoding: detailsData, as: UTF8.self)

        let workout = HKWorkout(
            activityType: .traditionalStrengthTraining,
            start: startedAt,
            end: endedAt,
            workoutEvents: nil,
            totalEnergyBurned: nil,
            totalDistance: nil,
            metadata: [
                HKMetadataKeySyncIdentifier: sessionID,
                HKMetadataKeySyncVersion: syncVersion,
                HKMetadataKeyWorkoutBrandName: "Sasha's Gym",
                "com.sashasgym.healthkit.exerciseCount": details.exerciseCount,
                "com.sashasgym.healthkit.setCount": details.setCount,
                "com.sashasgym.healthkit.totalReps": details.totalReps,
                "com.sashasgym.healthkit.weightedVolumeLb": details.weightedVolumeLb,
                "com.sashasgym.healthkit.setDetailsJSON": detailsJSON,
                "com.sashasgym.healthkit.workoutNotes": details.readableNotes,
            ]
        )
        try await healthStore.save(workout)
    }

    private struct WorkoutDetails: Encodable {
        let schemaVersion: Int
        let exercises: [ExerciseDetails]
        let exerciseCount: Int
        let setCount: Int
        let totalReps: Int
        let weightedVolumeLb: Double

        var readableNotes: String {
            var lines = [
                "Sasha's Gym — Strength Training",
                "\(exerciseCount) exercises • \(setCount) sets • \(totalReps) reps",
            ]
            if weightedVolumeLb > 0 {
                lines[1] += " • \(Self.formatNumber(weightedVolumeLb)) lb total volume"
            }

            for exercise in exercises {
                lines.append("")
                lines.append(exercise.name)
                for set in exercise.sets {
                    lines.append("Set \(set.number) — \(set.readableDescription)")
                }
            }
            return lines.joined(separator: "\n")
        }

        init(workoutExercises: [WorkoutExercise]) {
            let exerciseDetails: [ExerciseDetails] = workoutExercises.compactMap { workoutExercise -> ExerciseDetails? in
                let sets = workoutExercise.meaningfulSets
                guard !sets.isEmpty else { return nil }
                return ExerciseDetails(
                    name: workoutExercise.exercise.name,
                    type: workoutExercise.exercise.exerciseType,
                    sets: sets.enumerated().map { index, set in
                        ExerciseSetDetails(
                            number: index + 1,
                            repetitions: workoutExercise.exercise.usesTimedMetrics ? nil : set.repsValue,
                            weightLb: workoutExercise.exercise.usesTimedMetrics ? nil : set.weightValue,
                            durationSeconds: workoutExercise.exercise.usesTimedMetrics ? set.repsValue : nil,
                            effortPercent: workoutExercise.exercise.usesTimedMetrics ? set.weightValue : nil
                        )
                    }
                )
            }
            schemaVersion = 2
            exercises = exerciseDetails
            exerciseCount = exerciseDetails.count
            var calculatedSetCount = 0
            var calculatedTotalReps = 0
            var calculatedWeightedVolumeLb = 0.0
            for exercise in exerciseDetails {
                calculatedSetCount += exercise.sets.count
                for set in exercise.sets {
                    calculatedTotalReps += set.repetitions ?? 0
                    calculatedWeightedVolumeLb += (set.weightLb ?? 0) * Double(set.repetitions ?? 0)
                }
            }
            setCount = calculatedSetCount
            totalReps = calculatedTotalReps
            weightedVolumeLb = calculatedWeightedVolumeLb
        }

        private static func formatNumber(_ value: Double) -> String {
            value.formatted(.number.grouping(.automatic).precision(.fractionLength(0...2)))
        }
    }

    private struct ExerciseDetails: Encodable {
        let name: String
        let type: String
        let sets: [ExerciseSetDetails]
    }

    private struct ExerciseSetDetails: Encodable {
        let number: Int
        let repetitions: Int?
        let weightLb: Double?
        let durationSeconds: Int?
        let effortPercent: Double?

        var readableDescription: String {
            if let durationSeconds {
                var description = "\(durationSeconds) sec"
                if let effortPercent, effortPercent > 0 {
                    description += " • \(Self.formatNumber(effortPercent))% effort"
                }
                return description
            }

            guard let repetitions else { return "Completed" }
            guard let weightLb, weightLb > 0 else { return "\(repetitions) reps" }
            return "\(repetitions) reps × \(Self.formatNumber(weightLb)) lb"
        }

        private static func formatNumber(_ value: Double) -> String {
            value.formatted(.number.grouping(.automatic).precision(.fractionLength(0...2)))
        }
    }

    private enum HealthKitError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            "Apple Health is not available on this device."
        }
    }
}
