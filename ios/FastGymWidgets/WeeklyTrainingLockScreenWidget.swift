import SwiftUI
import WidgetKit

/// A compact summary of this week's training volume for the Lock Screen.
struct WeeklyTrainingLockScreenWidget: Widget {
    let kind = "WeeklyTrainingLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WeeklyTrainingLockScreenProvider()) { entry in
            WeeklyTrainingLockScreenView(entry: entry)
                // Required on iOS 17+; without this, Lock Screen shows
                // "Please adopt containerBackground API" (truncated on circular widgets).
                .containerBackground(for: .widget) {}
        }
        .configurationDisplayName("Weekly Training")
        .description("Keep this week's training volume on your Lock Screen.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct WeeklyTrainingLockScreenEntry: TimelineEntry {
    let date: Date
    let totalSets: Int
    let trainedMuscleCount: Int
    let nextMuscle: String?
}

private struct WeeklyTrainingLockScreenProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeeklyTrainingLockScreenEntry {
        .init(date: .now, totalSets: 24, trainedMuscleCount: 5, nextMuscle: "Hamstrings")
    }

    func getSnapshot(in context: Context, completion: @escaping (WeeklyTrainingLockScreenEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : loadEntry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeeklyTrainingLockScreenEntry>) -> Void) {
        let now = Date()
        completion(Timeline(
            entries: [loadEntry(at: now)],
            policy: .after(now.addingTimeInterval(15 * 60))
        ))
    }

    private func loadEntry(at date: Date) -> WeeklyTrainingLockScreenEntry {
        let snapshot = loadSnapshot()?.adjustedForCurrentWeek(at: date)
        let muscles = snapshot?.muscles ?? []
        let nextMuscle = snapshot?.recommendations
            .sorted {
                if $0.currentSets != $1.currentSets { return $0.currentSets < $1.currentSets }
                return ($0.lastTrainedAt ?? 0) < ($1.lastTrainedAt ?? 0)
            }
            .first?
            .name

        return .init(
            date: date,
            totalSets: muscles.reduce(0) { $0 + $1.sets },
            trainedMuscleCount: muscles.count,
            nextMuscle: nextMuscle
        )
    }

    private func loadSnapshot() -> WeeklyBodyMapSnapshot? {
        guard let defaults = UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup),
              let data = defaults.data(forKey: WeeklyBodyMapStorage.snapshotKey) else {
            return nil
        }
        return try? JSONDecoder().decode(WeeklyBodyMapSnapshot.self, from: data)
    }
}

private struct WeeklyTrainingLockScreenView: View {
    let entry: WeeklyTrainingLockScreenEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 1) {
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(.caption.weight(.semibold))
                Text("\(entry.totalSets)")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                Text("sets")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
            }
            .widgetLabel("\(entry.totalSets) sets this week")

        case .accessoryRectangular:
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(.system(size: 25, weight: .bold))
                    .frame(width: 29)

                VStack(alignment: .leading, spacing: 2) {
                    Text("WEEKLY TRAINING")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.75)
                        .lineLimit(1)
                    Text(entry.totalSets == 0 ? "Ready when you are" : "This week")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                    Text(nextWorkoutText)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }

                Spacer(minLength: 4)

                LockScreenMetric(value: "\(entry.totalSets)", label: "sets", icon: "figure.strengthtraining.traditional")
            }
            .widgetLabel("\(entry.totalSets) sets across \(entry.trainedMuscleCount) muscles this week")

        default:
            Text(inlineText)
                .widgetLabel("Weekly training")
        }
    }

    private var nextWorkoutText: String {
        guard let nextMuscle = entry.nextMuscle else {
            return entry.totalSets == 0 ? "Ready when you are" : "Keep the momentum going"
        }
        return "Next focus: \(nextMuscle)"
    }

    private var inlineText: String {
        if entry.totalSets == 0 { return "Weekly Training: Ready when you are" }
        return "Weekly Training: \(entry.totalSets) sets across \(entry.trainedMuscleCount) muscles"
    }
}

struct TrainingStreakLockScreenWidget: Widget {
    let kind = "TrainingStreakLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TrainingInsightsProvider()) { entry in
            TrainingStreakLockScreenView(entry: entry)
                .containerBackground(for: .widget) {}
        }
        .configurationDisplayName("Training Streak")
        .description("Keep your current training streak in view.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LeastTrainedLockScreenWidget: Widget {
    let kind = "LeastTrainedLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TrainingInsightsProvider()) { entry in
            LeastTrainedLockScreenView(entry: entry)
                .containerBackground(for: .widget) {}
        }
        .configurationDisplayName("Least Trained")
        .description("See the muscle groups that need attention this week.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct TrainingInsightsEntry: TimelineEntry {
    let date: Date
    let insights: TrainingWidgetInsights
}

private struct TrainingInsightsProvider: TimelineProvider {
    func placeholder(in context: Context) -> TrainingInsightsEntry {
        .init(
            date: .now,
            insights: TrainingWidgetInsights(
                streak: 4,
                lastWorkoutTitle: "Upper Body",
                leastTrainedMuscles: ["Hamstrings", "Calves", "Rear Delts"],
                workoutDays: [0, 1, 2, 3, 5].compactMap {
                    Calendar.current.date(byAdding: .day, value: -$0, to: .now).map(TrainingCalendarDay.key)
                }
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (TrainingInsightsEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : loadEntry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TrainingInsightsEntry>) -> Void) {
        let now = Date()
        completion(Timeline(entries: [loadEntry(at: now)], policy: .after(now.addingTimeInterval(15 * 60))))
    }

    private func loadEntry(at date: Date) -> TrainingInsightsEntry {
        let insights: TrainingWidgetInsights
        if let defaults = UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup),
           let data = defaults.data(forKey: WeeklyBodyMapStorage.trainingInsightsKey),
           let saved = try? JSONDecoder().decode(TrainingWidgetInsights.self, from: data) {
            insights = saved
        } else {
            insights = TrainingWidgetInsights(streak: 0, lastWorkoutTitle: nil, leastTrainedMuscles: [])
        }
        return .init(date: date, insights: insights)
    }
}

/// The streak at a glance: a flame and the day count, plus this week's
/// workout days on the rectangular widget.
private struct TrainingStreakLockScreenView: View {
    let entry: TrainingInsightsEntry
    @Environment(\.widgetFamily) private var family

    private var streak: Int { entry.insights.streak }
    private var dayWord: String { streak == 1 ? "day" : "days" }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: -1) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .widgetAccentable()
                    Text("\(streak)")
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
            }
            .widgetLabel("\(streak)-day training streak")

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 5) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .widgetAccentable()
                    Text("\(streak)")
                        .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                    Text(streak == 0 ? "Start a streak today" : "\(dayWord) streak")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                StreakWeekRow(date: entry.date, workoutDays: Set(entry.insights.workoutDays ?? []))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetLabel("\(streak)-day training streak")

        default:
            Label(streak == 0 ? "Start a streak today" : "\(streak)-day streak", systemImage: "flame.fill")
                .widgetLabel("Training streak")
        }
    }
}

/// This week's days, trained ones filled, today ringed.
private struct StreakWeekRow: View {
    let date: Date
    let workoutDays: Set<String>

    var body: some View {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        // Dots run edge to edge: the first lines up with the flame above it.
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                if index > 0 { Spacer(minLength: 0) }
                let trained = workoutDays.contains(TrainingCalendarDay.key(day))
                let isToday = calendar.isDate(day, inSameDayAs: date)
                VStack(spacing: 2) {
                    ZStack {
                        if trained {
                            Circle().fill(.primary).widgetAccentable()
                        } else {
                            Circle().fill(.primary.opacity(0.18))
                        }
                        if isToday && !trained {
                            Circle().stroke(.primary, lineWidth: 1.5)
                        }
                    }
                    .frame(width: 13, height: 13)
                    Text(String(calendar.veryShortStandaloneWeekdaySymbols[calendar.component(.weekday, from: day) - 1]))
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(width: 21)
                }
                .frame(width: 13)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct LeastTrainedLockScreenView: View {
    let entry: TrainingInsightsEntry
    @Environment(\.widgetFamily) private var family

    private var focusText: String {
        entry.insights.leastTrainedMuscles.prefix(2).joined(separator: " · ")
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 2) {
                Image(systemName: "target")
                    .font(.caption.weight(.semibold))
                Text("FOCUS")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                Text(entry.insights.leastTrainedMuscles.isEmpty ? "—" : "\(entry.insights.leastTrainedMuscles.count)")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
            }
            .widgetLabel(accessibilityText)

        case .accessoryRectangular:
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "target")
                    .font(.system(size: 25, weight: .bold))
                    .frame(width: 29)

                VStack(alignment: .leading, spacing: 2) {
                    Text("LEAST TRAINED")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.75)
                        .lineLimit(1)
                    Text(focusText.isEmpty ? "All caught up" : focusText)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                    Text(focusText.isEmpty ? "Your next focus will appear here" : "This week's focus")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }

                Spacer(minLength: 4)

                LockScreenMetric(
                    value: "\(entry.insights.leastTrainedMuscles.count)",
                    label: "areas",
                    icon: "target"
                )
            }
            .widgetLabel(accessibilityText)

        default:
            Text(focusText.isEmpty ? "Training Focus: All caught up" : "Training Focus: \(focusText)")
                .widgetLabel(accessibilityText)
        }
    }

    private var accessibilityText: String {
        focusText.isEmpty ? "No least trained muscles this week" : "Least trained this week: \(focusText)"
    }
}

private struct LockScreenMetric: View {
    let value: String
    let label: String
    let icon: String

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))

            Text(value)
                .font(.system(size: 23, weight: .bold, design: .rounded).monospacedDigit())
                .lineLimit(1)

            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(minWidth: 32)
        .layoutPriority(1)
    }
}

#Preview(as: .accessoryCircular) {
    WeeklyTrainingLockScreenWidget()
} timeline: {
    WeeklyTrainingLockScreenEntry(date: .now, totalSets: 24, trainedMuscleCount: 5, nextMuscle: "Hamstrings")
}

#Preview(as: .accessoryRectangular) {
    WeeklyTrainingLockScreenWidget()
} timeline: {
    WeeklyTrainingLockScreenEntry(date: .now, totalSets: 24, trainedMuscleCount: 5, nextMuscle: "Hamstrings")
}
