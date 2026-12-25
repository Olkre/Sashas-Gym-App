import ActivityKit
import AppIntents
import Foundation
import SwiftUI
import WidgetKit

@main
struct FastGymWidgetBundle: WidgetBundle {
    var body: some Widget {
        FastGymWidgets()
        WeeklyBodyMapWidget()
        TrainingCalendarWidget()
        WeeklyTrainingLockScreenWidget()
        TrainingStreakLockScreenWidget()
        LeastTrainedLockScreenWidget()
    }
}

struct FastGymWidgets: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FastGymWorkoutAttributes.self) { context in
            WorkoutLiveActivityLockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.82))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 8) {
                        WorkoutLiveActivityMetric(
                            title: "Session",
                            value: WorkoutSessionDurationText(state: context.state)
                        )
                    }
                    .padding(.leading, 10)
                    .padding(.top, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutLiveActivityMetric(
                        title: "Sets",
                        value: Text("\(context.state.setCount)")
                    )
                    .padding(.trailing, 10)
                    .padding(.top, 4)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    WorkoutLiveActivityBreakRow(context: context)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)
                }
            } compactLeading: {
                // A small badge; the timer beside it is what matters.
                if context.state.isOnBreak {
                    CompactLiveActivityIcon(isOnBreak: true)
                } else {
                    AppWorkoutIcon(isOnBreak: false, size: 14)
                }
            } compactTrailing: {
                CompactLiveActivityStatus(context: context)
            } minimal: {
                if context.state.isOnBreak, let breakEndDate = context.state.breakEndDate {
                    BreakCountdownText(
                        breakEndDate: breakEndDate,
                        isOverdue: context.isBreakOver
                    )
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                } else {
                    AppWorkoutIcon(isOnBreak: false, size: 18)
                }
            }
            .keylineTint(context.state.isOnBreak ? .orange : .teal)
            .widgetURL(URL(string: "fastgym://workout"))
        }
    }
}

private struct AppWorkoutIcon: View {
    let isOnBreak: Bool
    var size: CGFloat = 24

    var body: some View {
        Group {
            if isOnBreak {
                Image(systemName: "timer")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(.orange)
            } else if let uiImage = UIImage(named: "small_logo") {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(.teal)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct CompactLiveActivityIcon: View {
    let isOnBreak: Bool

    var body: some View {
        Image(systemName: isOnBreak ? "timer" : "figure.strengthtraining.traditional")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(isOnBreak ? .orange : .teal)
    }
}

/// The system updates the seconds while the app is suspended. Bound the
/// countdown at zero so a delayed redraw can't show unsigned overtime.
private struct BreakCountdownText: View {
    let breakEndDate: Date
    let isOverdue: Bool

    var body: some View {
        Group {
            if isOverdue {
                Text("−\(Text(breakEndDate, style: .timer))")
            } else {
                Text(timerInterval: min(Date.now, breakEndDate)...breakEndDate, countsDown: true)
            }
        }
        .foregroundStyle(isOverdue ? Color.red : Color.orange)
        .contentTransition(.numericText(countsDown: !isOverdue))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.72)
        .id(breakEndDate)
    }
}

private struct CompactLiveActivityStatus: View {
    let context: ActivityViewContext<FastGymWorkoutAttributes>

    var body: some View {
        Group {
            if let breakEndDate = context.state.breakEndDate {
                BreakCountdownText(
                    breakEndDate: breakEndDate,
                    isOverdue: context.isBreakOver
                )
            } else {
                WorkoutSessionDurationText(state: context.state)
                    .foregroundStyle(.teal)
            }
        }
        .font(.system(size: 15, weight: .bold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        // Timer text claims all the width it's offered, so give it a fixed
        // width that fits "-12:34" at full size.
        .frame(width: 54, alignment: .trailing)
    }
}

private struct WorkoutLiveActivityLockScreenView: View {
    let context: ActivityViewContext<FastGymWorkoutAttributes>

    var body: some View {
        HStack(spacing: 12) {
            AppWorkoutIcon(isOnBreak: context.state.isOnBreak, size: 24)
                .frame(width: 46, height: 46)
                .background(
                    (context.state.isOnBreak ? Color.orange : Color.teal).opacity(0.22),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(context.attributes.workoutName.isEmpty ? context.state.exerciseName : context.attributes.workoutName)
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text("\(context.state.exerciseCount) exercises · \(context.state.setCount) sets")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            VStack(alignment: .trailing, spacing: 3) {
                Text(context.state.isOnBreak ? "BREAK" : "SESSION")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(.white.opacity(0.58))

                Group {
                    if let breakEndDate = context.state.breakEndDate {
                        BreakCountdownText(
                            breakEndDate: breakEndDate,
                            isOverdue: context.isBreakOver
                        )
                    } else {
                        WorkoutSessionDurationText(state: context.state)
                            .foregroundStyle(.white)
                    }
                }
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .frame(minWidth: 58, alignment: .trailing)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .widgetURL(URL(string: "fastgym://workout"))
    }
}

private struct WorkoutSessionDurationText: View {
    let state: FastGymWorkoutAttributes.ContentState

    var body: some View {
        if let sessionEndDate = state.sessionEndDate {
            Text(Self.durationFormatter.string(
                from: max(0, sessionEndDate.timeIntervalSince(state.sessionStartDate))
            ) ?? "0:00")
        } else {
            Text(state.sessionStartDate, style: .timer)
        }
    }

    private static let durationFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .positional
        formatter.zeroFormattingBehavior = [.pad]
        return formatter
    }()
}

private struct WorkoutLiveActivityMetric<Value: View>: View {
    let title: String
    let value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)

            value
                .font(.headline.monospacedDigit())
        }
    }
}

private struct WorkoutLiveActivityBreakRow: View {
    let context: ActivityViewContext<FastGymWorkoutAttributes>

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    context.isBreakOver ? "Break finished" :
                        (context.state.isOnBreak ? "Break" : "Workout active")
                )
                .font(.caption.weight(.semibold))

                if let breakEndDate = context.state.breakEndDate {
                    VStack(alignment: .leading, spacing: 2) {
                        BreakCountdownText(
                            breakEndDate: breakEndDate,
                            isOverdue: context.isBreakOver
                        )
                        .font(.headline.monospacedDigit())

                        Text("\(context.state.exerciseCount) exercises · \(context.state.setCount) sets")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("\(context.state.exerciseCount) exercises · \(context.state.setCount) sets")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            WorkoutBreakButton(isOnBreak: context.state.isOnBreak, offersCheckIn: context.state.offersCheckIn == true)
        }
    }
}

private extension ActivityViewContext where Attributes == FastGymWorkoutAttributes {
    var isBreakOver: Bool {
        guard let deadline = state.breakEndDate else { return false }
        return state.isBreakOver || (isStale && deadline <= state.expiresAt)
    }
}

private struct WorkoutBreakButton: View {
    let isOnBreak: Bool
    var offersCheckIn = false

    var body: some View {
        if isOnBreak {
            Button(intent: EndWorkoutBreakIntent()) {
                Label("Reset", systemImage: "xmark.circle")
                    .font(.caption.weight(.bold))
                    .labelStyle(.titleAndIcon)
                    .frame(height: 28)
            }
            .buttonStyle(.borderedProminent)
            .tint(.secondary)
        } else if offersCheckIn {
            // Opens SGym, which opens the saved gym app link or Shortcut.
            Link(destination: URL(string: "fastgym://checkin")!) {
                Label("Check in", systemImage: "qrcode")
                    .font(.caption.weight(.bold))
                    .labelStyle(.titleAndIcon)
                    .frame(height: 28)
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
        } else {
            Button(intent: OpenAppIntent()) {
                Label("Open App", systemImage: "arrow.up.forward.app")
                    .font(.caption.weight(.bold))
                    .labelStyle(.titleAndIcon)
                    .frame(height: 28)
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
        }
    }
}

struct StartWorkoutBreakIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Start Break"
    static var description = IntentDescription("Starts a workout break.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        for activity in Activity<FastGymWorkoutAttributes>.activities {
            let duration = activity.content.state.breakDurationSeconds
            let breakEndDate = Date().addingTimeInterval(duration)
            var state = activity.content.state
            state.inactivityDeadline = Date().addingTimeInterval(25 * 60)
            state.breakEnd = breakEndDate
            await activity.update(ActivityContent(state: state, staleDate: breakEndDate))
        }
        return .result()
    }
}

struct EndWorkoutBreakIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "End Break"
    static var description = IntentDescription("Ends the current workout break.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        for activity in Activity<FastGymWorkoutAttributes>.activities {
            var state = activity.content.state
            state.inactivityDeadline = Date().addingTimeInterval(25 * 60)
            state.breakEnd = nil
            await activity.update(ActivityContent(state: state, staleDate: state.inactivityDeadline))
        }
        UserDefaults.standard.removeObject(forKey: "FastGym.breakEndDate")
        return .result()
    }
}

struct OpenAppIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Open App"
    static var description = IntentDescription("Opens the SGym application.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        return .result()
    }
}
