import SwiftUI

struct WeeklyCategoryActivity: Decodable {
    let categoryName: String
    let sessions: [WeeklyCategorySession]
    let lastExercise: WeeklyCategoryLastExercise?
}

struct WeeklyCategorySession: Decodable, Identifiable {
    let sessionId: String
    let startedAt: Double
    let endedAt: Double?
    let title: String?
    let exercises: [WeeklyCategoryExercise]

    var id: String { sessionId }

    var startedAtDate: Date {
        Date(timeIntervalSince1970: startedAt / 1_000)
    }
}

struct WeeklyCategoryExercise: Decodable, Identifiable {
    let exerciseName: String
    let setCount: Int

    var id: String { exerciseName }
}

struct WeeklyCategoryLastExercise: Decodable {
    let exerciseName: String
    let trainedAt: Double
    let setCount: Int

    var trainedAtDate: Date {
        Date(timeIntervalSince1970: trainedAt / 1_000)
    }
}

struct WeeklyCategoryActivityArgs: Encodable {
    let categoryId: String
    let timeZone: String
}

struct WeeklyCategoryActivitySheet: View {
    @Environment(\.dismiss) private var dismiss

    let target: WeeklyTargetItem
    let authToken: String?
    let exercises: [Exercise]
    let weeklyTargets: [WeeklyTargetItem]

    @State private var activity: WeeklyCategoryActivity?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    private var recommendations: [ExerciseRecommendation] {
        ExerciseRecommendationEngine.recommendationsForCategory(
            categoryName: target.name,
            exercises: exercises,
            weeklyTargets: weeklyTargets
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let activity {
                    ScrollView {
                        VStack(alignment: .leading, spacing: AppTheme.Spacing.content) {
                            if activity.sessions.isEmpty {
                                emptyStateContent(activity: activity)
                            } else {
                                weeklyActivityContent(activity: activity)
                            }
                        }
                        .padding(AppTheme.Spacing.screen)
                    }
                } else {
                    ContentUnavailableView(
                        "Couldn't load activity",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage ?? "Try again later.")
                    )
                }
            }
            .navigationTitle(target.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    @ViewBuilder
    private func weeklyActivityContent(activity: WeeklyCategoryActivity) -> some View {
        let totalSets = activity.sessions.reduce(0) { $0 + $1.exercises.reduce(0) { $0 + $1.setCount } }
        let totalExercises = activity.sessions.reduce(0) { $0 + $1.exercises.count }

        VStack(alignment: .leading, spacing: AppTheme.Spacing.standard) {
            HStack(spacing: AppTheme.Spacing.standard) {
                summaryStat(value: "\(activity.sessions.count)", label: "Sessions")
                summaryStat(value: "\(totalExercises)", label: "Exercises")
                summaryStat(value: "\(totalSets)", label: "Sets")
            }

            Text("This week")
                .font(.headline)

            ForEach(activity.sessions) { session in
                sessionCard(session)
            }
        }
    }

    @ViewBuilder
    private func emptyStateContent(activity: WeeklyCategoryActivity) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.content) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
                Text("Nothing logged this week")
                    .font(.headline)

                Text("No \(activity.categoryName.lowercased()) sets yet this week. Here is what you can do next.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(AppTheme.Spacing.content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))

            if let lastExercise = activity.lastExercise {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
                    Text("Last time")
                        .font(.headline)

                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(lastExercise.exerciseName)
                                .font(.subheadline.weight(.semibold))
                            Text(relativeDateText(for: lastExercise.trainedAtDate))
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        Spacer()
                        Text("\(lastExercise.setCount) sets")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
                .padding(AppTheme.Spacing.content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            } else if let lastTrainedDate = target.lastTrainedDate {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
                    Text("Last time")
                        .font(.headline)
                    Text("You last trained \(activity.categoryName.lowercased()) \(relativeDateText(for: lastTrainedDate).lowercased()).")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding(AppTheme.Spacing.content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            }

            if !recommendations.isEmpty {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.standard) {
                    Text("Try these")
                        .font(.headline)

                    ForEach(recommendations) { recommendation in
                        HStack(alignment: .top, spacing: AppTheme.Spacing.standard) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(recommendation.exercise.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                Text(recommendation.reason)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            Text(recommendation.exercise.exerciseTypeDisplay)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(AppTheme.secondarySurface, in: Capsule())
                        }
                        .padding(AppTheme.Spacing.content)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
        }
    }

    private func summaryStat(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
            Text(label)
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.content)
        .background(AppTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 14))
    }

    private func sessionCard(_ session: WeeklyCategorySession) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sessionDateText(for: session.startedAtDate))
                    .font(.subheadline.weight(.semibold))
                if let title = session.title, !title.isEmpty {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }

            VStack(spacing: 8) {
                ForEach(session.exercises) { exercise in
                    HStack {
                        Text(exercise.exerciseName)
                            .font(.subheadline)
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        Text("\(exercise.setCount) sets")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(AppTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(AppTheme.Spacing.content)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private func sessionDateText(for date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return "Today"
        }
        if Calendar.current.isDateInYesterday(date) {
            return "Yesterday"
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func relativeDateText(for date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return "Today"
        }
        if Calendar.current.isDateInYesterday(date) {
            return "Yesterday"
        }
        return date.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }

    private func load() async {
        guard let authToken else {
            isLoading = false
            errorMessage = "Sign in to view category activity."
            return
        }

        do {
            activity = try await client.query(
                path: "home:weeklyCategoryActivity",
                args: WeeklyCategoryActivityArgs(
                    categoryId: target.id,
                    timeZone: TimeZone.current.identifier
                ),
                authToken: authToken,
                as: WeeklyCategoryActivity.self
            )
            if activity == nil {
                errorMessage = "Category activity is unavailable."
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}
