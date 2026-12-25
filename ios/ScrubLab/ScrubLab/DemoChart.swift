import Charts
import SwiftUI

/// Demo mode's stand-in for the controls: a lift's recent sessions as
/// estimated one-rep max, with today's set as the last point. Scrubbing the
/// weight or reps moves today's point and the headline number live, so the
/// ruler has something to drive.
struct DemoChart: View {
    var unit: ScrubUnit
    /// Today's starting weight; past sessions are fractions of it.
    var start: Double
    var weight: Double
    var reps: Double

    /// Past sessions as (fraction of today's starting weight, reps).
    private static let history: [(weight: Double, reps: Double)] = [
        (0.78, 8), (0.8, 8), (0.83, 7), (0.85, 8), (0.87, 8), (0.9, 7), (0.93, 8), (0.96, 8),
    ]

    private struct Point: Identifiable {
        let id: Int
        let label: String
        let value: Double
        let today: Bool
    }

    /// Epley's estimate.
    private static func oneRepMax(_ weight: Double, _ reps: Double) -> Double {
        reps <= 1 ? weight : weight * (1 + reps / 30)
    }

    private var points: [Point] {
        let grain = unit.steps.first ?? 1
        var points = Self.history.enumerated().map { index, past in
            let w = (start * past.weight / grain).rounded() * grain
            // Weekly sessions, the oldest first.
            let weeksAgo = Self.history.count - index
            let date = Calendar.current.date(byAdding: .day, value: -7 * weeksAgo, to: .now) ?? .now
            return Point(id: index, label: date.formatted(.dateTime.month(.abbreviated).day()),
                         value: Self.oneRepMax(w, past.reps), today: false)
        }
        points.append(Point(id: points.count, label: "Today", value: Self.oneRepMax(weight, reps), today: true))
        return points
    }

    var body: some View {
        let points = points
        let today = points.last!.value
        let best = points.dropLast().map(\.value).max() ?? today
        let first = points.first?.label
        let values = points.map(\.value)
        let low = values.min()!, high = values.max()!
        let pad = max(5, (high - low) * 0.2)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Estimated 1RM")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Int(today.rounded()))")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(scrubAccent)
                            .contentTransition(.numericText(value: today))
                        Text(unit.label).font(.headline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }

            Chart(points) { point in
                AreaMark(x: .value("Session", point.label), yStart: .value("Floor", low - pad), yEnd: .value("1RM", point.value))
                    .foregroundStyle(LinearGradient(colors: [scrubAccent.opacity(0.22), scrubAccent.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Session", point.label), y: .value("1RM", point.value))
                    .foregroundStyle(scrubAccent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .interpolationMethod(.monotone)
                PointMark(x: .value("Session", point.label), y: .value("1RM", point.value))
                    .foregroundStyle(point.today ? scrubAccent : Color.secondary.opacity(0.5))
                    .symbolSize(point.today ? 140 : 30)
                RuleMark(y: .value("Best", best))
                    .foregroundStyle(Color.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            .chartYScale(domain: (low - pad)...(high + pad))
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let label = value.as(String.self) {
                            Text(label == "Today" || label == first ? label : "")
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) {
                    AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                    AxisValueLabel()
                }
            }
            .frame(height: 180)
        }
        .animation(.smooth(duration: 0.25), value: weight)
        .animation(.smooth(duration: 0.25), value: reps)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(demoCardBackground))
    }
}
