import SwiftUI

struct HomeHighlightsStrip: View {
    let calendarSummary: CalendarSummary
    let selectedMonth: Date
    var isCompact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    private let weeklyGoalTarget = 5

    var body: some View {
        HStack(alignment: .center, spacing: isCompact ? 8 : 16) {
            HighlightMetricView(
                symbol: "flame.fill",
                tint: streakTint,
                label: "Streak",
                value: "\(calendarSummary.streak) \(calendarSummary.streak == 1 ? "day" : "days")",
                isCompact: isCompact
            )

            HighlightMetricView(
                symbol: "figure.strengthtraining.traditional",
                tint: monthlyLiftsTint,
                label: monthLiftsLabel,
                value: "\(monthSessionCount) lift\(monthSessionCount == 1 ? "" : "s")",
                isCompact: isCompact,
                monthIdentity: selectedMonthIdentity,
                reduceMotion: reduceMotion
            )

            HighlightMetricView(
                symbol: "flag.pattern.checkered",
                tint: weeklyTint,
                label: "Weekly",
                value: "\(weekSessionCount)/\(weeklyGoalTarget)",
                isCompact: isCompact
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var monthSessionCount: Int {
        let calendar = Calendar.current
        let monthAnchor = selectedMonth

        return calendarSummary.sessions.reduce(into: 0) { total, session in
            guard let date = session.dateValue,
                  calendar.isDate(date, equalTo: monthAnchor, toGranularity: .month) else {
                return
            }

            total += session.count
        }
    }

    private var monthLiftsLabel: String {
        "\(selectedMonth.formatted(.dateTime.month(.abbreviated))) lifts"
    }

    private var selectedMonthIdentity: Int {
        let components = Calendar.current.dateComponents([.year, .month], from: selectedMonth)
        return (components.year ?? 0) * 100 + (components.month ?? 0)
    }

    private var streakTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? Color(red: 1, green: 0.35, blue: 0.12)
            : ActivityColorSettings.highestColor(from: higherActivityHex)
    }

    private var monthlyLiftsTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? AppTheme.accent
            : ActivityColorSettings.bodyMapColor(at: 0.76, from: higherActivityHex)
    }

    private var weeklyTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? Color(red: 0.22, green: 0.74, blue: 0.38)
            : ActivityColorSettings.bodyMapColor(at: 0.56, from: higherActivityHex)
    }

    private var weekSessionCount: Int {
        let calendar = Calendar.current
        let now = Date()

        return calendarSummary.sessions.reduce(into: 0) { total, session in
            guard let date = session.dateValue,
                  calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) else {
                return
            }

            total += session.count
        }
    }
}

private struct HighlightMetricView: View {
    let symbol: String
    let tint: Color
    let label: String
    let value: String
    var isCompact = false
    var monthIdentity: Int? = nil
    var reduceMotion = false

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: isCompact ? 20 : 23, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tint)
                .frame(width: isCompact ? 24 : 28, height: 28)

            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let monthIdentity {
                        ZStack(alignment: .leading) {
                            Text(label)
                                .id(monthIdentity)
                                .transition(monthLabelTransition)
                        }
                        .clipped()
                        .animation(
                            reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0),
                            value: monthIdentity
                        )
                    } else {
                        Text(label)
                    }
                }
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .textCase(.uppercase)
                .tracking(-0.25)
                .foregroundStyle(AppTheme.secondaryText)

                Text(value)
                    .font(.system(size: isCompact ? 16 : 19, weight: .bold, design: .rounded))
                    .tracking(-0.65)
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .contentTransition(.numericText())
                    .animation(
                        reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0),
                        value: value
                    )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var monthLabelTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .move(edge: .bottom).combined(with: .opacity),
            removal: .move(edge: .top).combined(with: .opacity)
        )
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.secondaryText)

            Text(value)
                .font(.title2.bold())
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))
    }
}

struct RecentSessionRow: View {
    let session: RecentSession
    let isFirst: Bool
    let isLast: Bool
    var isCompact = false

    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    var body: some View {
        HStack(alignment: .center, spacing: isCompact ? 10 : 12) {
            sessionIcon

            VStack(alignment: .leading, spacing: isCompact ? 2 : 4) {
                Text(session.titleText)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .allowsTightening(true)
                    .minimumScaleFactor(0.92)

                HStack(spacing: 6) {
                    Text("\(session.totalSets) sets")

                    Circle()
                        .fill(AppTheme.secondaryText.opacity(0.55))
                        .frame(width: 3, height: 3)
                        .accessibilityHidden(true)

                    if let relativeDateText {
                        Text(relativeDateText)
                    } else {
                        Text(session.startedAtDate.formatted(date: .abbreviated, time: .omitted))
                    }
                }
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            sessionChevron
        }
        .padding(.horizontal, isCompact ? 8 : 10)
        .padding(.vertical, isCompact ? 4 : 6)
        .frame(maxWidth: .infinity, minHeight: isCompact ? 54 : 64, alignment: .leading)
        .background(AppTheme.surface, in: rowShape)
    }

    @ViewBuilder
    private var sessionIcon: some View {
        if let representativeExercise = session.representativeExercise {
            SessionExerciseIcon(sessionExercise: representativeExercise, size: isCompact ? 38 : 42)
                .environment(\.sessionExerciseIconColorHex, ActivityColorSettings.defaultHigherHex)
                .foregroundStyle(sessionIconTint)
                .frame(width: isCompact ? 38 : 42, height: isCompact ? 38 : 42)
        } else {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(sessionIconTint)
                .frame(width: isCompact ? 38 : 42, height: isCompact ? 38 : 42)
        }
    }

    private var sessionIconTint: Color {
        guard !ActivityColorSettings.isDefaultColor(higherActivityHex) else {
            switch session.totalSets {
            case 0: return .gray
            case 1...3: return .indigo
            case 4...7: return .blue
            case 8...12: return .cyan
            case 13...18: return .green
            case 19...25: return .orange
            default: return .red
            }
        }

        let intensity: Double
        switch session.totalSets {
        case 0: intensity = 0.2
        case 1...3: intensity = 0.35
        case 4...7: intensity = 0.5
        case 8...12: intensity = 0.65
        case 13...18: intensity = 0.78
        case 19...25: intensity = 0.9
        default: intensity = 1
        }
        return ActivityColorSettings.bodyMapColor(at: intensity, from: higherActivityHex)
    }

    private var actionTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    private var sessionChevron: some View {
        let arrow = Image(systemName: "arrow.right")
            .font(.system(size: 13.7, weight: .medium))
            .foregroundStyle(actionTint)
            .frame(width: 40, height: 34)

        return Group {
            if #available(iOS 26.0, *) {
                arrow.glassEffect(
                    .regular.tint(actionTint.opacity(0.18)).interactive(),
                    in: Capsule()
                )
            } else {
                arrow.background(actionTint.opacity(0.16), in: Capsule())
            }
        }
        .accessibilityHidden(true)
    }

    private var relativeDateText: String? {
        guard session.isWithinRecentMonth else {
            return nil
        }

        return session.startedAtDate.formatted(
            .relative(presentation: .named, unitsStyle: .abbreviated)
        )
        .replacingOccurrences(of: ".", with: "")
    }

    private var rowShape: UnevenRoundedRectangle {
        let outerRadius: CGFloat = 20
        let innerRadius: CGFloat = 10

        return UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? outerRadius : innerRadius,
            bottomLeadingRadius: isLast ? outerRadius : innerRadius,
            bottomTrailingRadius: isLast ? outerRadius : innerRadius,
            topTrailingRadius: isFirst ? outerRadius : innerRadius,
            style: .continuous
        )
    }
}

private extension CalendarSessionSummary {
    var dateValue: Date? {
        Self.dayFormatter.date(from: date)
    }

    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
