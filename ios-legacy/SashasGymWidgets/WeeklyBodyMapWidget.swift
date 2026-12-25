import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct WeeklyBodyMapWidget: Widget {
    let kind = "WeeklyBodyMapWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WeeklyBodyMapProvider()) { entry in
            WeeklyBodyMapWidgetView(entry: entry)
                .containerBackground(WidgetPalette.surface, for: .widget)
        }
        .configurationDisplayName("Weekly Body Map")
        .description("See which muscle groups you trained this week.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private typealias WeeklyMuscle = WeeklyBodyMapSnapshot.Muscle
private typealias RecommendedMuscle = WeeklyBodyMapSnapshot.Recommendation

extension WeeklyBodyMapSnapshot.Recommendation: Identifiable {
    var id: String { name }

    var lastTrainedDate: Date? {
        lastTrainedAt.map { Date(timeIntervalSince1970: $0 / 1_000) }
    }
}

private struct WeeklyBodyMapEntry: TimelineEntry {
    let date: Date
    let muscles: [WeeklyMuscle]
    let recommendations: [RecommendedMuscle]
    let gender: BodyMapGender
    let activityColorHex: String
}

private struct WeeklyBodyMapProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeeklyBodyMapEntry {
        WeeklyBodyMapEntry(
            date: .now,
            muscles: Self.samples,
            recommendations: Self.recommendationSamples,
            gender: .male,
            activityColorHex: WeeklyBodyMapStorage.defaultActivityColorHex
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (WeeklyBodyMapEntry) -> Void) {
        if context.isPreview {
            completion(WeeklyBodyMapEntry(
                date: .now,
                muscles: Self.samples,
                recommendations: Self.recommendationSamples,
                gender: .male,
                activityColorHex: WeeklyBodyMapStorage.activityColorHex()
            ))
        } else {
            completion(loadEntry(at: .now))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeeklyBodyMapEntry>) -> Void) {
        let now = Date()
        completion(Timeline(
            entries: [loadEntry(at: now)],
            // This is a request, not a guarantee: WidgetKit may defer it based
            // on its battery and refresh budget. App-originated reloads update
            // sooner whenever workout or dashboard data changes.
            policy: .after(now.addingTimeInterval(15 * 60))
        ))
    }

    private func loadEntry(at date: Date) -> WeeklyBodyMapEntry {
        let snapshot = loadSnapshot()?.adjustedForCurrentWeek(at: date)
        return WeeklyBodyMapEntry(
            date: date,
            muscles: snapshot?.muscles ?? [],
            recommendations: snapshot?.recommendations ?? [],
            gender: WeeklyBodyMapStorage.bodyMapGender(),
            activityColorHex: WeeklyBodyMapStorage.activityColorHex()
        )
    }

    private func loadSnapshot() -> WeeklyBodyMapSnapshot? {
        guard let defaults = UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup) else {
            return nil
        }

        if let data = defaults.data(forKey: WeeklyBodyMapStorage.snapshotKey),
           let snapshot = try? JSONDecoder().decode(WeeklyBodyMapSnapshot.self, from: data) {
            return snapshot
        }

        // Keep data visible while upgrading from builds that stored the two
        // arrays separately. The app replaces this with a dated snapshot.
        let muscles = defaults.data(forKey: WeeklyBodyMapStorage.legacyMuscleKey)
            .flatMap { try? JSONDecoder().decode([WeeklyMuscle].self, from: $0) }
            ?? []
        let recommendations = defaults.data(forKey: WeeklyBodyMapStorage.legacyRecommendationsKey)
            .flatMap { try? JSONDecoder().decode([RecommendedMuscle].self, from: $0) }
            ?? []
        guard !muscles.isEmpty || !recommendations.isEmpty else { return nil }

        let now = Date()
        return WeeklyBodyMapSnapshot(
            ownerID: "",
            generatedAt: now,
            weekStart: WeeklyBodyMapSnapshot.weekStart(for: now),
            muscles: muscles,
            recommendations: recommendations
        )
    }

    private static let samples = [
        WeeklyMuscle(name: "Upper Chest", sets: 9),
        WeeklyMuscle(name: "Lats", sets: 7),
        WeeklyMuscle(name: "Quadriceps", sets: 5),
    ]

    private static let recommendationSamples = [
        RecommendedMuscle(name: "Hamstrings", currentSets: 0, targetSets: 8, lastTrainedAt: Date.now.addingTimeInterval(-7 * 86_400).timeIntervalSince1970 * 1_000),
        RecommendedMuscle(name: "Calves", currentSets: 1, targetSets: 6, lastTrainedAt: Date.now.addingTimeInterval(-4 * 86_400).timeIntervalSince1970 * 1_000),
        RecommendedMuscle(name: "Rear Delts", currentSets: 2, targetSets: 8, lastTrainedAt: Date.now.addingTimeInterval(-2 * 86_400).timeIntervalSince1970 * 1_000),
        RecommendedMuscle(name: "Biceps", currentSets: 3, targetSets: 8, lastTrainedAt: Date.now.addingTimeInterval(-3 * 86_400).timeIntervalSince1970 * 1_000),
    ]
}

private struct WeeklyBodyMapWidgetView: View {
    let entry: WeeklyBodyMapEntry
    @Environment(\.widgetFamily) private var family

    private var totalSets: Int { entry.muscles.reduce(0) { $0 + $1.sets } }
    private var recommendedMuscles: [RecommendedMuscle] {
        entry.recommendations.sorted {
            if $0.currentSets != $1.currentSets { return $0.currentSets < $1.currentSets }
            return ($0.lastTrainedAt ?? 0) < ($1.lastTrainedAt ?? 0)
        }
    }

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                mediumLayout
            case .systemLarge:
                largeLayout
            default:
                smallLayout
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.muscles.isEmpty ? "No muscles trained this week" : "Weekly body map, \(totalSets) total sets")
    }

    private var smallLayout: some View {
        VStack(spacing: 6) {
            WidgetBodyMap(
                muscles: entry.muscles,
                recommendations: entry.recommendations,
                gender: entry.gender,
                activityColorHex: entry.activityColorHex
            )
                .frame(maxWidth: .infinity)
                .frame(maxHeight: .infinity)

            metadataRow(isCompact: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var mediumLayout: some View {
        HStack(spacing: 14) {
            mediumBodyMapTile
            mediumRecommendationTile
        }
        .padding(2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var mediumBodyMapTile: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("THIS WEEK")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.65)
                    .foregroundStyle(WidgetPalette.secondaryText)

                Spacer(minLength: 4)

                Text("\(totalSets) sets")
                    .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(WidgetBodyMapPalette.activityColor(for: 1, from: entry.activityColorHex))
                    .lineLimit(1)
            }

            WidgetBodyMap(
                muscles: entry.muscles,
                recommendations: entry.recommendations,
                gender: entry.gender,
                activityColorHex: entry.activityColorHex
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            metadataRow(isCompact: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WidgetPalette.tileSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(WidgetPalette.tileBorder, lineWidth: 1)
        }
    }

    private var mediumRecommendationTile: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This week's target")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            recommendationSection(limit: 2, isCompact: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var largeLayout: some View {
        VStack(spacing: 14) {
            WidgetBodyMap(
                muscles: entry.muscles,
                recommendations: entry.recommendations,
                gender: entry.gender,
                activityColorHex: entry.activityColorHex
            )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)

            if recommendedMuscles.isEmpty {
                recommendationSection(limit: 4, isCompact: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LargeRecommendationGrid(
                    recommendations: Array(recommendedMuscles.prefix(4)),
                    activityColorHex: entry.activityColorHex
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func metadataRow(isCompact: Bool) -> some View {
        HStack(spacing: isCompact ? 5 : 8) {
            Text("This week")
                .font(.system(size: isCompact ? 10 : 12, weight: .semibold, design: .rounded))

            Circle()
                .fill(WidgetPalette.secondaryText.opacity(0.55))
                .frame(width: 3, height: 3)

            Text(statusText)
                .font(.system(size: isCompact ? 10 : 12, weight: .medium, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Button(intent: RefreshWeeklyBodyMapIntent()) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: isCompact ? 9 : 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh widget")
        }
        .foregroundStyle(WidgetPalette.secondaryText)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    private func recommendationSection(limit: Int, isCompact: Bool) -> some View {
        if recommendedMuscles.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Recommended to train")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(WidgetPalette.secondaryText)
                Text("Your next targets will appear after a workout.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            RecommendedTrainList(
                recommendations: Array(recommendedMuscles.prefix(limit)),
                isCompact: isCompact,
                activityColorHex: entry.activityColorHex
            )
        }
    }

    private var statusText: String {
        if entry.muscles.isEmpty {
            return "No muscles trained"
        }
        return "\(entry.muscles.count) muscles • \(totalSets) sets"
    }
}

/// Refreshes the widget from its shared app-group snapshot. It cannot fetch
/// the server while the app is closed; use the app's refresh button for that.
struct RefreshWeeklyBodyMapIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh Weekly Body Map"
    static var description = IntentDescription("Reloads the latest saved workout data.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyBodyMapWidget")
        return .result()
    }
}

private struct RecommendedTrainList: View {
    let recommendations: [RecommendedMuscle]
    let isCompact: Bool
    let activityColorHex: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(recommendations) { recommendation in
                WeeklyTargetWidgetCard(
                    recommendation: recommendation,
                    isCompact: isCompact,
                    activityColorHex: activityColorHex
                )
            }
        }
    }
}

private struct LargeRecommendationGrid: View {
    let recommendations: [RecommendedMuscle]
    let activityColorHex: String

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible())
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This week's target")
                .font(.headline)

            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(recommendations) { recommendation in
                    WeeklyTargetWidgetCard(
                        recommendation: recommendation,
                        isCompact: false,
                        activityColorHex: activityColorHex
                    )
                        .padding(.vertical, 6)
                }
            }
        }
    }
}

private struct WeeklyTargetWidgetCard: View {
    let recommendation: RecommendedMuscle
    let isCompact: Bool
    let activityColorHex: String

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 5 : 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(recommendation.name == "Upper Legs" ? "Legs" : recommendation.name)
                    .font(.system(
                        size: isCompact ? 9.9 : 12.6,
                        weight: .semibold,
                        design: .rounded
                    ))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)

                if !lastTrainedText.isEmpty {
                    Text(lastTrainedText)
                        .font(.system(size: isCompact ? 9 : 10))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 0)

                HStack(spacing: 0) {
                    Text("\(recommendation.currentSets)")
                    Text("/\(recommendation.targetSets)")
                        .foregroundStyle(WidgetPalette.secondaryText)
                }
                .font(.system(size: isCompact ? 10 : 11, weight: .bold).monospacedDigit())
                .fixedSize()
                .accessibilityLabel("\(recommendation.currentSets) of \(recommendation.targetSets) sets")
            }

            SegmentedProgress(
                current: recommendation.currentSets,
                target: recommendation.targetSets,
                activityColorHex: activityColorHex
            )
                .frame(height: isCompact ? 16 : 17)
        }
        .padding(.horizontal, isCompact ? 8 : 0)
        .padding(.vertical, isCompact ? 8 : 0)
    }

    private var lastTrainedText: String {
        guard let date = recommendation.lastTrainedDate else { return "" }
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "1d" }
        let days = Calendar.current.dateComponents([.day], from: date, to: .now).day ?? 0
        return "\(max(1, days))d"
    }
}

private struct SegmentedProgress: View {
    let current: Int
    let target: Int
    let activityColorHex: String
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var segmentCount: Int {
        max(1, min(target, 12))
    }

    var body: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 2
            let width = max(3, (proxy.size.width - spacing * CGFloat(segmentCount - 1)) / CGFloat(segmentCount))

            HStack(spacing: spacing) {
                ForEach(0..<segmentCount, id: \.self) { index in
                    let isFilled = index < filledSegments
                    segmentShape(index: index, width: width)
                        .fill(segmentColor(isFilled: isFilled))
                        .overlay {
                            if isFilled, renderingMode == .fullColor {
                                segmentShape(index: index, width: width)
                                    .fill(Color.black.opacity(shadeOpacity(for: index)))
                            }
                        }
                        .widgetAccentable(isFilled)
                        .frame(width: width)
                }
            }
        }
    }

    private func segmentColor(isFilled: Bool) -> Color {
        guard renderingMode == .fullColor else {
            // In accented/vibrant rendering, `.primary` can resolve to the
            // same light color as the widget background on the Home Screen.
            // Use a fixed dark source so both filled and empty segments keep
            // enough contrast after WidgetKit applies its tint.
            return Color.black.opacity(isFilled ? 0.82 : 0.18)
        }
        return isFilled ? progressColor : Color.secondary.opacity(0.28)
    }

    private func segmentShape(index: Int, width: CGFloat) -> UnevenRoundedRectangle {
        let innerRadius = min(5, max(2, width * 0.2))
        let outerRadius = min(8, max(innerRadius, width * 0.4))
        return UnevenRoundedRectangle(
            cornerRadii: .init(
                topLeading: index == 0 ? outerRadius : innerRadius,
                bottomLeading: index == 0 ? outerRadius : innerRadius,
                bottomTrailing: index == segmentCount - 1 ? outerRadius : innerRadius,
                topTrailing: index == segmentCount - 1 ? outerRadius : innerRadius
            ),
            style: .continuous
        )
    }

    private func shadeOpacity(for index: Int) -> Double {
        switch filledSegments - index {
        case 1: return 0.35
        case 2: return 0.25
        case 3: return 0.15
        default: return 0
        }
    }

    private var filledSegments: Int {
        guard target > 0 else { return 0 }
        return min(segmentCount, Int((Double(current) / Double(target) * Double(segmentCount)).rounded(.up)))
    }

    private var progressColor: Color {
        let ratio = target > 0 ? Double(current) / Double(target) : 0
        if !WidgetBodyMapPalette.isDefaultColor(activityColorHex) {
            let shade = 0.82 + min(max(ratio, 0), 1) * 0.18
            return WidgetBodyMapPalette.activityColor(for: shade, from: activityColorHex)
        }
        if ratio >= 1 { return .green }
        if ratio < 0.33 { return .orange }
        if ratio < 0.55 { return .purple }
        if ratio < 0.8 { return .blue }
        return .cyan
    }
}

private struct WidgetBodyMap: View {
    let muscles: [WeeklyMuscle]
    let recommendations: [RecommendedMuscle]
    let gender: BodyMapGender
    let activityColorHex: String
    @Environment(\.widgetRenderingMode) private var renderingMode

    // A single set should remain low intensity rather than becoming green merely
    // because it is the highest value in a sparse week.
    private var maxSets: Int { max(3, muscles.map(\.sets).max() ?? 0) }
    private var bodyMapBounds: CGRect {
        gender == .female
            ? CGRect(x: 0, y: -24, width: 604, height: 614)
            : CGRect(x: 0, y: -24, width: 533, height: 614)
    }

    private var scoreByMuscleId: [Int: Int] {
        Dictionary(grouping: muscles.compactMap { muscle -> (Int, Int)? in
            guard let id = WidgetMuscleResolver.resolveId(muscle.name) else {
                return nil
            }
            return (id, muscle.sets)
        }, by: \.0)
        .mapValues { $0.reduce(0) { $0 + $1.1 } }
    }

    var body: some View {
        GeometryReader { proxy in
            let verticalInset: CGFloat = 12
            let scale = min(
                proxy.size.width / bodyMapBounds.width,
                max(0, proxy.size.height - verticalInset * 2) / bodyMapBounds.height
            )
            let offsetX = (proxy.size.width - bodyMapBounds.width * scale) / 2 - bodyMapBounds.minX * scale
            let offsetY = (proxy.size.height - bodyMapBounds.height * scale) / 2
                + verticalInset
                - bodyMapBounds.minY * scale
            let transform = CGAffineTransform.identity
                .translatedBy(x: offsetX, y: offsetY)
                .scaledBy(x: scale, y: scale)

            ZStack {
                if gender == .female {
                    ForEach(0..<FemaleMuscleMapSVGRegistry.heads.count, id: \.self) { index in
                        FemaleMuscleMapSVGRegistry.heads[index]
                            .applying(transform)
                            .fill(inactiveBodyColor)
                    }
                    ForEach(1...17, id: \.self) { muscleId in
                        if let paths = FemaleMuscleMapSVGRegistry.musclePaths[muscleId] {
                            ForEach(0..<paths.count, id: \.self) { pathIndex in
                                paths[pathIndex]
                                    .applying(transform)
                                    .fill(displayColor(for: muscleId))
                                    .widgetAccentable(isActive(muscleId))
                            }
                        }
                    }
                } else {
                    ForEach(0..<MuscleMapSVGRegistry.heads.count, id: \.self) { index in
                        MuscleMapSVGRegistry.heads[index]
                            .applying(transform)
                            .fill(inactiveBodyColor)
                    }
                    ForEach(1...17, id: \.self) { muscleId in
                        if let paths = MuscleMapSVGRegistry.musclePaths[muscleId] {
                            ForEach(0..<paths.count, id: \.self) { pathIndex in
                                paths[pathIndex]
                                    .applying(transform)
                                    .fill(displayColor(for: muscleId))
                                    .widgetAccentable(isActive(muscleId))
                            }
                        }
                    }
                }
            }
        }
    }

    private var inactiveBodyColor: Color {
        renderingMode == .fullColor
            ? WidgetPalette.body
            : Color.black.opacity(0.22)
    }

    private func isActive(_ muscleId: Int) -> Bool {
        (scoreByMuscleId[muscleId] ?? 0) > 0
    }

    private func displayColor(for muscleId: Int) -> Color {
        guard renderingMode != .fullColor else {
            return color(for: muscleId)
        }

        guard let sets = scoreByMuscleId[muscleId], sets > 0 else {
            return inactiveBodyColor
        }

        // Accented and vibrant modes replace RGB values but preserve alpha.
        // Keep activation readable even when the system makes both groups the
        // same monochrome color, while retaining a sense of training volume.
        let intensity: Double
        if let targetSets = WidgetBodyMapTargetResolver.targetSets(
            for: muscleId,
            from: recommendations
        ) {
            intensity = min(1, Double(sets) / targetSets)
        } else {
            intensity = min(1, Double(sets) / Double(maxSets))
        }

        return Color.black.opacity(0.58 + intensity * 0.42)
    }

    private func color(for muscleId: Int) -> Color {
        guard let sets = scoreByMuscleId[muscleId], sets > 0 else {
            return WidgetPalette.body
        }

        if let targetSets = WidgetBodyMapTargetResolver.targetSets(
            for: muscleId,
            from: recommendations
        ) {
            return WidgetBodyMapPalette.targetColor(
                for: sets,
                targetSets: targetSets,
                activityColorHex: activityColorHex
            )
        }

        if !recommendations.isEmpty {
            return WidgetBodyMapPalette.lowIntensityColor(activityColorHex: activityColorHex)
        }

        return WidgetBodyMapPalette.relativeColor(
            for: sets,
            maxSets: maxSets,
            activityColorHex: activityColorHex
        )
    }
}

private enum WidgetBodyMapPalette {
    static func lowIntensityColor(activityColorHex: String) -> Color {
        activityColor(for: 0, from: activityColorHex)
    }

    static func targetColor(for sets: Int, targetSets: Double, activityColorHex: String) -> Color {
        activityColor(for: targetSets > 0 ? Double(sets) / targetSets : 0, from: activityColorHex)
    }

    static func relativeColor(for sets: Int, maxSets: Int, activityColorHex: String) -> Color {
        activityColor(for: maxSets > 0 ? Double(sets) / Double(maxSets) : 0, from: activityColorHex)
    }

    static func isDefaultColor(_ hex: String) -> Bool {
        hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).uppercased()
            == WeeklyBodyMapStorage.defaultActivityColorHex
    }

    static func activityColor(for rawRatio: Double, from hex: String) -> Color {
        let selected = components(from: hex)
        let palette: [(red: Double, green: Double, blue: Double)]
        if isDefaultColor(hex) {
            palette = [
                (1.00, 0.98, 0.44), // #FFFA70
                (1.00, 0.85, 0.11), // #FFDA1C
                (0.78, 0.89, 0.00), // #C7E300
                (0.49, 0.84, 0.25), // #7DD640
                (0.34, 0.68, 0.12), // #57AD1F
                (0.22, 0.56, 0.00)  // #389000
            ]
        } else {
            let lighter: [(red: Double, green: Double, blue: Double)] = [0.85, 0.65, 0.40].map { white in
                (
                    selected.red + (1 - selected.red) * white,
                    selected.green + (1 - selected.green) * white,
                    selected.blue + (1 - selected.blue) * white
                )
            }
            palette = lighter + [
                selected,
                (selected.red * 0.85, selected.green * 0.85, selected.blue * 0.85),
                (selected.red * 0.70, selected.green * 0.70, selected.blue * 0.70)
            ]
        }

        let ratio = min(max(rawRatio, 0), 1)
        let scaledPosition = ratio * Double(palette.count - 1)
        let lowerIndex = min(Int(scaledPosition.rounded(.down)), palette.count - 2)
        let lower = palette[lowerIndex]
        let upper = palette[lowerIndex + 1]
        let fraction = scaledPosition - Double(lowerIndex)

        return Color(
            red: lower.red + (upper.red - lower.red) * fraction,
            green: lower.green + (upper.green - lower.green) * fraction,
            blue: lower.blue + (upper.blue - lower.blue) * fraction
        )
    }

    private static func components(from hex: String) -> (red: Double, green: Double, blue: Double) {
        let value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard value.count == 6, let rgb = UInt32(value, radix: 16) else {
            return (Double(48) / 255, Double(163) / 255, Double(46) / 255)
        }
        return (
            Double((rgb >> 16) & 0xFF) / 255,
            Double((rgb >> 8) & 0xFF) / 255,
            Double(rgb & 0xFF) / 255
        )
    }
}

private enum WidgetBodyMapTargetResolver {
    private static let categoryByMuscleID: [Int: String] = [
        1: "chest",
        2: "chest",
        3: "triceps",
        4: "shoulders",
        5: "shoulders",
        6: "biceps",
        7: "back",
        8: "shoulders",
        9: "forearms",
        10: "core",
        11: "core",
        12: "upper legs",
        13: "upper legs",
        14: "upper legs",
        15: "back",
        16: "calves",
        17: "back",
    ]

    private static let regionCountByCategory: [String: Int] =
        Dictionary(grouping: categoryByMuscleID.values, by: { $0 })
            .mapValues { $0.count }

    static func targetSets(
        for muscleID: Int,
        from recommendations: [RecommendedMuscle]
    ) -> Double? {
        guard let category = categoryByMuscleID[muscleID],
              let regionCount = regionCountByCategory[category],
              let target = recommendations.first(where: {
                  normalize($0.name) == category
              }),
              target.targetSets > 0 else {
            return nil
        }

        return Double(target.targetSets) / Double(regionCount)
    }

    private static func normalize(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .joined(separator: " ")
    }
}

private enum WidgetPalette {
    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.118, green: 0.122, blue: 0.132, alpha: 1)
            : .white
    })

    static let secondaryText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.70, green: 0.715, blue: 0.735, alpha: 1)
            : UIColor(red: 0.219, green: 0.219, blue: 0.219, alpha: 0.7)
    })

    static let body = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.31, green: 0.36, blue: 0.45, alpha: 1)
            : UIColor(red: 0.86, green: 0.875, blue: 0.89, alpha: 1) // #DBDFE3
    })

    static let progressTrack = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.16)
            : UIColor(white: 0, alpha: 0.12)
    })

    static let gridProgress = Color(red: 0.12, green: 0.36, blue: 1.0)

    static let tileSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.155, blue: 0.175, alpha: 1)
            : UIColor(red: 0.969, green: 0.976, blue: 0.984, alpha: 1)
    })

    static let tileBorder = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.10)
            : UIColor(white: 0, alpha: 0.07)
    })

    static let separator = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.10)
            : UIColor(white: 0, alpha: 0.10)
    })
}

private enum WidgetMuscleResolver {
    static func resolveId(_ rawName: String) -> Int? {
        let name = rawName.lowercased().replacingOccurrences(of: "-", with: " ")

        if name.contains("upper chest") { return 2 }
        if name.contains("lower chest") || name.contains("chest") { return 1 }
        if name.contains("tricep") { return 3 }
        if name.contains("front delt") { return 4 }
        if name.contains("side delt") { return 5 }
        if name.contains("bicep") { return 6 }
        if name.contains("lat") { return 7 }
        if name.contains("rear delt") { return 8 }
        if name.contains("forearm") { return 9 }
        if name.contains("ab") || name == "core" { return 10 }
        if name.contains("oblique") { return 11 }
        if name.contains("hamstring") { return 12 }
        if name.contains("quad") { return 13 }
        if name.contains("glute") { return 14 }
        if name.contains("trap") { return 15 }
        if name.contains("calf")
            || name.contains("calves")
            || name.contains("gastrocnemius")
            || name.contains("soleus") {
            return 16
        }
        if name.contains("lower back") { return 17 }
        return nil
    }
}

#Preview(as: .systemMedium) {
    WeeklyBodyMapWidget()
} timeline: {
    WeeklyBodyMapEntry(
        date: .now,
        muscles: [
            WeeklyMuscle(name: "Upper Chest", sets: 9),
            WeeklyMuscle(name: "Lats", sets: 7),
            WeeklyMuscle(name: "Quadriceps", sets: 5),
        ],
        recommendations: [
            RecommendedMuscle(name: "Hamstrings", currentSets: 0, targetSets: 8, lastTrainedAt: Date.now.addingTimeInterval(-7 * 86_400).timeIntervalSince1970 * 1_000),
            RecommendedMuscle(name: "Calves", currentSets: 1, targetSets: 6, lastTrainedAt: Date.now.addingTimeInterval(-4 * 86_400).timeIntervalSince1970 * 1_000),
        ],
        gender: .male,
        activityColorHex: WeeklyBodyMapStorage.defaultActivityColorHex
    )
}
