import ActivityKit
import AppIntents
import Foundation
import SwiftUI
import WidgetKit

@main
struct SashasGymWidgets: WidgetBundle {
    var body: some Widget {
        WeeklyBodyMapWidget()
        WeeklyTrainingLockScreenWidget()
        TrainingStreakLockScreenWidget()
        LeastTrainedLockScreenWidget()
        WorkoutSessionLiveActivityWidget()
    }
}

struct WorkoutSessionLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutSessionAttributes.self) { context in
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
                if context.state.isOnBreak {
                    CompactLiveActivityIcon(isOnBreak: true)
                } else {
                    AppWorkoutIcon(isOnBreak: false, size: 18)
                }
            } compactTrailing: {
                // Sole Live Activity: leading + trailing form one island.
                CompactLiveActivityStatus(context: context)
            } minimal: {
                // Multiple Live Activities: the system drops compact leading/trailing
                // and only shows `minimal` (attached or detached). Its icon-sized
                // slot can fit the countdown or an icon, but not both.
                if context.state.isOnBreak, let breakEndDate = context.state.breakEndDate {
                    BreakCountdownText(
                        breakEndDate: breakEndDate
                    )
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                } else {
                    AppWorkoutIcon(isOnBreak: false, size: 18)
                }
            }
            .keylineTint(context.state.isOnBreak ? .orange : .teal)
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
            .font(.caption.weight(.bold))
            .foregroundStyle(isOnBreak ? .orange : .teal)
    }
}

/// Counts down to `breakEndDate` with a system-driven interval timer, so the
/// countdown keeps moving while the widget extension is suspended. The timer
/// clamps at 0:00 once the deadline passes: it never shows a sign, and it
/// doesn't depend on `isStale` or a pushed `isBreakOver` flipping in time
/// (that was the source of the unsigned count-up followed by a "-" later).
private struct BreakCountdownText: View {
    let breakEndDate: Date

    var body: some View {
        Text(timerInterval: min(Date.now, breakEndDate)...breakEndDate, countsDown: true)
            .foregroundStyle(Color.orange)
            .contentTransition(.numericText(countsDown: true))
            .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.72)
        // A Live Activity can receive several break resets in quick succession.
        // Give each deadline its own archived timer renderer so SwiftUI can't
        // keep counting from the previous break's date.
        .id(breakEndDate)
    }
}

private struct CompactLiveActivityStatus: View {
    let context: ActivityViewContext<WorkoutSessionAttributes>

    var body: some View {
        Group {
            if let breakEndDate = context.state.breakEndDate {
                BreakCountdownText(
                    breakEndDate: breakEndDate
                )
            } else {
                WorkoutSessionDurationText(state: context.state)
                    .foregroundStyle(.teal)
            }
        }
        .font(.system(size: 11, weight: .bold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.72)
        // Extra width on break so elapsed values don't clip after the deadline.
        .frame(width: context.state.isOnBreak ? 48 : 42, alignment: .trailing)
    }
}

private struct WorkoutLiveActivityLockScreenView: View {
    let context: ActivityViewContext<WorkoutSessionAttributes>

    var body: some View {
        HStack(spacing: 12) {
            AppWorkoutIcon(isOnBreak: context.state.isOnBreak, size: 24)
                .frame(width: 46, height: 46)
                .background(
                    (context.state.isOnBreak ? Color.orange : Color.teal).opacity(0.22),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(context.attributes.workoutName)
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
                            breakEndDate: breakEndDate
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
    }
}

private struct WorkoutSessionDurationText: View {
    let state: WorkoutSessionAttributes.ContentState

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
    let context: ActivityViewContext<WorkoutSessionAttributes>

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    context.state.isBreakOver ? "Break finished" :
                        (context.state.isOnBreak ? "Break" : "Workout active")
                )
                    .font(.caption.weight(.semibold))

                if let breakEndDate = context.state.breakEndDate {
                    VStack(alignment: .leading, spacing: 2) {
                        BreakCountdownText(
                            breakEndDate: breakEndDate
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

            WorkoutBreakButton(isOnBreak: context.state.isOnBreak)
        }
    }
}

private struct WorkoutBreakButton: View {
    let isOnBreak: Bool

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
