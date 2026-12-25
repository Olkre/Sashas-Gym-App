import Foundation
import SwiftUI

nonisolated struct ProgressChartSession: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let dateValue: Date?
    let sets: [ExerciseProgressSet]
    let isCurrent: Bool

    init(history: ExerciseProgressSession) {
        id = history.id
        label = Self.shortDateFormatter.string(from: history.dateValue ?? Date())
        dateValue = history.dateValue
        sets = history.sets
        isCurrent = false
    }

    init(id: String, label: String, dateValue: Date?, sets: [ExerciseProgressSet], isCurrent: Bool) {
        self.id = id
        self.label = label
        self.dateValue = dateValue
        self.sets = sets
        self.isCurrent = isCurrent
    }

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()
}

nonisolated struct ProgressChartBarModel: Identifiable, Equatable, Sendable {
    var id: String { session.id }
    let session: ProgressChartSession
    let totalHeight: CGFloat
    let segments: [ProgressChartSegment]
}

nonisolated struct ProgressChartSegment: Identifiable, Equatable, Sendable {
    let id: String
    let set: ExerciseProgressSet
    let labelItems: [ProgressChartSegmentLabel]
    let value: Double
    var height: CGFloat
    let colorIndex: Int
    let isPersonalRecord: Bool
    var isBottomSegment: Bool
    var isTopSegment: Bool
    var estimatedOneRepMax: Double? = nil
}

nonisolated struct ProgressChartSegmentLabel: Identifiable, Equatable, Sendable {
    var id: String { exerciseSet.id }
    let exerciseSet: ExerciseProgressSet
    let isPersonalRecord: Bool
}

nonisolated struct ProgressChartLayout: Equatable, Sendable {
    static let currentSessionID = "current-session"

    let sessions: [ProgressChartSession]
    let barModels: [ProgressChartBarModel]
    let canLoadMoreHistory: Bool

    var sessionIDs: [String] {
        sessions.map(\.id)
    }

    static func build(
        repHistory: [ExerciseProgressSession],
        currentSessionSets: [ExerciseProgressSet],
        historicalSessionLimit: Int,
        allowsLoadingMoreHistory: Bool,
        axisMode: ProgressChartAxisMode,
        metricStyle: ProgressChartMetricStyle,
        chartHeight: CGFloat
    ) -> ProgressChartLayout {
        let maximumHistoricalSessions = max(
            historicalSessionLimit - (currentSessionSets.isEmpty ? 0 : 1),
            0
        )
        let historical = Array(repHistory.prefix(maximumHistoricalSessions))
            .reversed()
            .map(ProgressChartSession.init(history:))

        let sessions: [ProgressChartSession]
        if currentSessionSets.isEmpty {
            sessions = Array(historical)
        } else {
            sessions = Array(historical) + [
                ProgressChartSession(
                    id: currentSessionID,
                    label: "Current",
                    dateValue: nil,
                    sets: currentSessionSets,
                    isCurrent: true
                )
            ]
        }

        let displayedHistoricalSessions = max(
            historicalSessionLimit - (currentSessionSets.isEmpty ? 0 : 1),
            0
        )
        let canLoadMoreHistory = allowsLoadingMoreHistory
            && repHistory.count > displayedHistoricalSessions

        let axisMode = metricStyle.usesTimedMetrics && axisMode == .oneRepMax ? .weight : axisMode
        let personalRecord = axisMode == .oneRepMax
            ? estimatedRecord(in: sessions)
            : personalRecord(in: sessions, metricStyle: metricStyle)
        let maxValue = maxValue(for: sessions, axisMode: axisMode)
        let barModels = sessions.map { session in
            var segments = segments(for: session, axisMode: axisMode, personalRecord: personalRecord)
            markVisibleSegmentEdges(&segments)
            let total = segments.reduce(0) { $0 + $1.value }
            let totalHeight = max(CGFloat(total / maxValue) * chartHeight, total > 0 ? 1 : 0)
            return ProgressChartBarModel(
                session: session,
                totalHeight: totalHeight,
                segments: segments.map { segment in
                    var segment = segment
                    segment.height = total > 0 ? CGFloat(segment.value / total) * totalHeight : 0
                    return segment
                }
            )
        }

        return ProgressChartLayout(
            sessions: sessions,
            barModels: barModels,
            canLoadMoreHistory: canLoadMoreHistory
        )
    }

    private static func maxValue(
        for sessions: [ProgressChartSession],
        axisMode: ProgressChartAxisMode
    ) -> Double {
        switch axisMode {
        case .reps:
            max(sessions.map { sessionTotal($0, axisMode: axisMode) }.max() ?? 0, 1)
        case .weight:
            max(sessions.flatMap(\.sets).map { max($0.weight, 0) }.max() ?? 0, 1)
        case .oneRepMax:
            max(sessions.flatMap(\.sets).map(estimatedOneRepMax).max() ?? 0, 1)
        }
    }

    private static func sessionTotal(_ session: ProgressChartSession, axisMode: ProgressChartAxisMode) -> Double {
        session.sets.reduce(0) { $0 + setValue($1, axisMode: axisMode) }
    }

    private static func setValue(_ set: ExerciseProgressSet, axisMode: ProgressChartAxisMode) -> Double {
        switch axisMode {
        case .reps:
            Double(max(set.reps, 0))
        case .weight:
            max(set.weight, 0)
        case .oneRepMax:
            estimatedOneRepMax(set)
        }
    }

    /// FastGym's Epley estimate. A single rep uses its actual load.
    static func estimatedOneRepMax(_ set: ExerciseProgressSet) -> Double {
        guard set.weight.isFinite, set.weight > 0, set.reps > 0 else { return 0 }
        let estimate = set.reps == 1 ? set.weight : set.weight * (1 + Double(set.reps) / 30)
        return estimate.isFinite ? estimate : 0
    }

    static func bestEstimatedOneRepMax(in sets: [ExerciseProgressSet]) -> (set: ExerciseProgressSet, value: Double)? {
        sets.map { (set: $0, value: estimatedOneRepMax($0)) }.filter { $0.value > 0 }.max { $0.value < $1.value }
    }

    private static func estimatedRecord(in sessions: [ProgressChartSession]) -> (sessionID: String, setID: String)? {
        let candidates = sessions.compactMap { session in
            bestEstimatedOneRepMax(in: session.sets).map { (session: session, best: $0) }
        }
        guard let maximum = candidates.map({ $0.best.value }).max(),
              let first = candidates.first(where: { abs($0.best.value - maximum) < 0.001 }) else { return nil }
        return (first.session.id, first.best.set.id)
    }

    private static func personalRecord(
        in sessions: [ProgressChartSession],
        metricStyle: ProgressChartMetricStyle
    ) -> (sessionID: String, setID: String)? {
        let allSets = sessions.flatMap { session in
            session.sets.map { set in
                (sessionID: session.id, set: set)
            }
        }

        let rankedSets: [(sessionID: String, set: ExerciseProgressSet)]
        switch metricStyle {
        case .strength:
            rankedSets = allSets.filter { $0.set.weight > 0 }
        case .timed:
            rankedSets = allSets.filter { $0.set.reps > 0 }
        }

        guard let bestSet = rankedSets.max(by: { lhs, rhs in
            isWorseRecord(lhs.set, than: rhs.set, metricStyle: metricStyle)
        }) else {
            return nil
        }

        let match = allSets.first {
            isSameRecord($0.set, as: bestSet.set, metricStyle: metricStyle)
        }
        guard let match else {
            return nil
        }
        return (sessionID: match.sessionID, setID: match.set.id)
    }

    private static func isWorseRecord(
        _ lhs: ExerciseProgressSet,
        than rhs: ExerciseProgressSet,
        metricStyle: ProgressChartMetricStyle
    ) -> Bool {
        switch metricStyle {
        case .strength:
            if lhs.weight != rhs.weight {
                return lhs.weight < rhs.weight
            }
            return lhs.reps < rhs.reps
        case .timed:
            if lhs.reps != rhs.reps {
                return lhs.reps < rhs.reps
            }
            return lhs.weight < rhs.weight
        }
    }

    private static func isSameRecord(
        _ lhs: ExerciseProgressSet,
        as rhs: ExerciseProgressSet,
        metricStyle: ProgressChartMetricStyle
    ) -> Bool {
        switch metricStyle {
        case .strength:
            return lhs.weight > 0
                && abs(lhs.weight - rhs.weight) < 0.001
                && lhs.reps == rhs.reps
        case .timed:
            return lhs.reps > 0
                && lhs.reps == rhs.reps
                && abs(lhs.weight - rhs.weight) < 0.001
        }
    }

    private static func isPersonalRecord(
        _ set: ExerciseProgressSet,
        in session: ProgressChartSession,
        personalRecord: (sessionID: String, setID: String)?
    ) -> Bool {
        guard let personalRecord else {
            return false
        }
        return session.id == personalRecord.sessionID && set.id == personalRecord.setID
    }

    private static func segments(
        for session: ProgressChartSession,
        axisMode: ProgressChartAxisMode,
        personalRecord: (sessionID: String, setID: String)?
    ) -> [ProgressChartSegment] {
        switch axisMode {
        case .reps:
            let sets = session.sets.sorted { first, second in
                if first.reps != second.reps {
                    return first.reps < second.reps
                }
                return first.weight < second.weight
            }

            return sets.enumerated().map { index, set in
                let isPersonalRecord = isPersonalRecord(set, in: session, personalRecord: personalRecord)
                return ProgressChartSegment(
                    id: "\(session.id)-\(set.id)-\(index)",
                    set: set,
                    labelItems: [
                        ProgressChartSegmentLabel(
                            exerciseSet: set,
                            isPersonalRecord: isPersonalRecord
                        )
                    ],
                    value: Double(max(set.reps, 0)),
                    height: 0,
                    colorIndex: index,
                    isPersonalRecord: isPersonalRecord,
                    isBottomSegment: false,
                    isTopSegment: false
                )
            }
        case .oneRepMax:
            guard let best = bestEstimatedOneRepMax(in: session.sets) else { return [] }
            let record = isPersonalRecord(best.set, in: session, personalRecord: personalRecord)
            return [ProgressChartSegment(id: "\(session.id)-1rm", set: best.set,
                labelItems: [ProgressChartSegmentLabel(exerciseSet: best.set, isPersonalRecord: record)],
                value: best.value, height: 0, colorIndex: 0, isPersonalRecord: record,
                isBottomSegment: true, isTopSegment: true, estimatedOneRepMax: best.value)]
        case .weight:
            let sets = session.sets
                .filter { $0.weight > 0 }
                .sorted { first, second in
                    if first.weight != second.weight {
                        return first.weight < second.weight
                    }
                    return first.reps < second.reps
                }

            let groupedSets = Dictionary(grouping: sets, by: \.weight)
                .sorted { $0.key < $1.key }

            var previousWeight = 0.0
            return groupedSets.enumerated().compactMap { index, groupedSet in
                let weight = groupedSet.key
                let labelItems = groupedSet.value
                    .map { set in
                        ProgressChartSegmentLabel(
                            exerciseSet: set,
                            isPersonalRecord: isPersonalRecord(set, in: session, personalRecord: personalRecord)
                        )
                    }
                    .sorted { first, second in
                        if first.isPersonalRecord != second.isPersonalRecord {
                            return first.isPersonalRecord
                        }
                        if first.exerciseSet.reps != second.exerciseSet.reps {
                            return first.exerciseSet.reps > second.exerciseSet.reps
                        }
                        return first.exerciseSet.id < second.exerciseSet.id
                    }
                guard let set = labelItems.first?.exerciseSet else {
                    return nil
                }
                let value = max(weight - previousWeight, 0)
                previousWeight = max(previousWeight, weight)
                guard value > 0 else {
                    return nil
                }

                return ProgressChartSegment(
                    id: "\(session.id)-\(set.id)-\(index)",
                    set: set,
                    labelItems: labelItems,
                    value: value,
                    height: 0,
                    colorIndex: index,
                    isPersonalRecord: labelItems.contains { $0.isPersonalRecord },
                    isBottomSegment: false,
                    isTopSegment: false
                )
            }
        }
    }

    private static func markVisibleSegmentEdges(_ segments: inout [ProgressChartSegment]) {
        guard !segments.isEmpty else {
            return
        }

        segments[0].isBottomSegment = true
        segments[segments.count - 1].isTopSegment = true
    }
}
