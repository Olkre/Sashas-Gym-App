import SwiftUI
import WidgetKit

/// This month's workout days, as on Home's calendar. Small shows the month;
/// medium adds the streak and this month's workout count.
struct TrainingCalendarWidget: Widget {
    let kind = "TrainingCalendarWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TrainingCalendarProvider()) { entry in
            TrainingCalendarWidgetView(entry: entry)
                .containerBackground(WidgetPalette.surface, for: .widget)
                .widgetURL(URL(string: "fastgym://home"))
        }
        .configurationDisplayName("Training Calendar")
        .description("See the days you trained this month.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TrainingCalendarEntry: TimelineEntry {
    let date: Date
    let workoutDays: Set<String>
    let streak: Int
    let activityColorHex: String
}

struct TrainingCalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> TrainingCalendarEntry {
        let calendar = Calendar.current
        let today = Date()
        let days = [0, 1, 3, 5, 6, 8, 10, 12, 13, 15].compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today).map(TrainingCalendarDay.key)
        }
        return .init(date: today, workoutDays: Set(days), streak: 2,
                     activityColorHex: WeeklyBodyMapStorage.defaultActivityColorHex)
    }

    func getSnapshot(in context: Context, completion: @escaping (TrainingCalendarEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : loadEntry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TrainingCalendarEntry>) -> Void) {
        let now = Date()
        // Redraw just after midnight so "today" moves even without app activity.
        let nextDay = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400 + 60)
        completion(Timeline(entries: [loadEntry(at: now)], policy: .after(nextDay)))
    }

    private func loadEntry(at date: Date) -> TrainingCalendarEntry {
        let defaults = UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup)
        let insights = defaults?.data(forKey: WeeklyBodyMapStorage.trainingInsightsKey)
            .flatMap { try? JSONDecoder().decode(TrainingWidgetInsights.self, from: $0) }
        return .init(
            date: date,
            workoutDays: Set(insights?.workoutDays ?? []),
            streak: insights?.streak ?? 0,
            activityColorHex: WeeklyBodyMapStorage.activityColorHex(in: defaults)
        )
    }
}

enum TrainingCalendarDay {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// Same "yyyy-MM-dd" key Home's calendar summary uses.
    static func key(_ date: Date) -> String { formatter.string(from: date) }
}

private struct TrainingCalendarWidgetView: View {
    let entry: TrainingCalendarEntry
    @Environment(\.widgetFamily) private var family

    private var calendar: Calendar { .current }
    private var accent: Color {
        WidgetBodyMapPalette.isDefaultColor(entry.activityColorHex)
            ? Color(red: 0x30 / 255, green: 0xA3 / 255, blue: 0x2E / 255)
            : WidgetBodyMapPalette.activityColor(for: 1, from: entry.activityColorHex)
    }

    private var monthDays: [Date] {
        guard let interval = calendar.dateInterval(of: .month, for: entry.date) else { return [] }
        let count = calendar.range(of: .day, in: .month, for: entry.date)?.count ?? 30
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    private var workoutsThisMonth: Int {
        monthDays.filter { entry.workoutDays.contains(TrainingCalendarDay.key($0)) }.count
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                HStack(spacing: 18) {
                    stats
                    grid(cellSpacing: 3)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        monthTitle
                        Spacer(minLength: 4)
                        streakLabel
                    }
                    grid(cellSpacing: 2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(workoutsThisMonth) workouts this month, \(entry.streak) day streak")
    }

    private var monthTitle: some View {
        Text(entry.date, format: .dateTime.month(.wide))
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .lineLimit(1)
    }

    private var streakLabel: some View {
        HStack(spacing: 2) {
            Image(systemName: "flame.fill")
                .font(.system(size: 10, weight: .semibold))
            Text("\(entry.streak)")
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
        }
        .foregroundStyle(entry.streak > 0 ? accent : WidgetPalette.secondaryText)
    }

    private var stats: some View {
        VStack(alignment: .leading, spacing: 0) {
            monthTitle
            Spacer(minLength: 8)
            stat(value: entry.streak, label: "day streak", highlighted: entry.streak > 0)
            Spacer(minLength: 8)
            stat(value: workoutsThisMonth, label: workoutsThisMonth == 1 ? "workout" : "workouts", highlighted: false)
        }
        .frame(width: 92, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func stat(value: Int, label: String, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)")
                .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(highlighted ? accent : .primary)
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(WidgetPalette.secondaryText)
        }
    }

    private func grid(cellSpacing: CGFloat) -> some View {
        let first = monthDays.first ?? entry.date
        let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let cells: [Date?] = Array(repeating: nil, count: leading) + monthDays.map { Optional($0) }
        let rows = stride(from: 0, to: cells.count, by: 7).map { start in
            (0..<7).map { start + $0 < cells.count ? cells[start + $0] : nil }
        }
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let weekdays = (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }

        return VStack(spacing: cellSpacing) {
            HStack(spacing: cellSpacing) {
                ForEach(0..<7, id: \.self) { index in
                    Text(weekdays[index])
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<rows.count, id: \.self) { row in
                HStack(spacing: cellSpacing) {
                    ForEach(0..<7, id: \.self) { column in
                        dayCell(rows[row][column])
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func dayCell(_ day: Date?) -> some View {
        if let day {
            let trained = entry.workoutDays.contains(TrainingCalendarDay.key(day))
            let isToday = calendar.isDate(day, inSameDayAs: entry.date)
            let isFuture = day > entry.date && !isToday
            GeometryReader { proxy in
                let size = min(proxy.size.width, proxy.size.height)
                ZStack {
                    if trained {
                        Circle().fill(accent).widgetAccentable()
                    } else if isToday {
                        Circle().stroke(accent, lineWidth: 1.5)
                    }
                    Text("\(calendar.component(.day, from: day))")
                        .font(.system(size: max(8, size * 0.45), weight: trained || isToday ? .bold : .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(trained ? Color.white : (isFuture ? WidgetPalette.secondaryText.opacity(0.45) : WidgetPalette.secondaryText))
                        .minimumScaleFactor(0.6)
                }
                .frame(width: size, height: size)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
