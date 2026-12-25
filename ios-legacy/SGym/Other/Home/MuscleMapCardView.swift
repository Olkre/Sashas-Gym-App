import SwiftUI
import UIKit

struct MuscleMapCardView: View {
    let items: [MuscleUsageSummaryItem]?
    let weeklyTargets: [WeeklyTargetItem]?
    let periodLabel: String
    let gender: BodyMapGender
    let weekStart: Date?
    let onShowCurrentWeek: (() -> Void)?
    let stacksMetadata: Bool
    let showsMetadata: Bool
    let diagramHeight: CGFloat
    let cardHeight: CGFloat
    let diagramPadding: CGFloat
    let diagramVerticalOffset: CGFloat
    let showsCardBackground: Bool
    let revealsOnAppear: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedMuscleId: Int? = nil
    @State private var isDiagramZoomed = false
    @State private var revealStartedAt: Date?
    @State private var displayedWeekKey = ""
    @State private var displayedItems: [MuscleUsageDisplayItem]?
    @State private var displayedTargets: [WeeklyTargetItem]?
    @State private var previousItems: [MuscleUsageDisplayItem]?
    @State private var previousTargets: [WeeklyTargetItem]?

    private var dataIdentity: String {
        let activity = muscleData.map { "\($0.id):\($0.sets):\($0.activity)" }.joined(separator: "|")
        let targets = weeklyTargets?.map { "\($0.id):\($0.targetSets)" }.joined(separator: "|") ?? "none"
        return "\(weekIdentity)|\(items == nil)|\(reduceMotion)|\(activity)|\(targets)"
    }

    private var muscleData: [MuscleUsageDisplayItem] {
        var setsByMuscleID: [Int: Int] = [:]
        var activityByMuscleID: [Int: Double] = [:]
        var exercisesByMuscleID: [Int: [MuscleUsageExerciseSummary]] = [:]

        for item in items ?? [] {
            let mapIDs = MuscleMapResolver.resolveIDs(for: item.name)
            guard !mapIDs.isEmpty else { continue }

            // Broad API categories such as "Chest" and "Shoulders" represent
            // several regions on the anatomy. Spread their sets across those
            // regions while ensuring every represented region is activated.
            let setsPerRegion = max(1, Int(ceil(Double(item.sets) / Double(mapIDs.count))))
            let activityPerRegion = (item.activationWeightedSets ?? Double(item.sets)) / Double(mapIDs.count)
            for mapID in mapIDs {
                setsByMuscleID[mapID, default: 0] += setsPerRegion
                activityByMuscleID[mapID, default: 0] += activityPerRegion
                exercisesByMuscleID[mapID, default: []].append(contentsOf: item.exercises)
            }
        }

        return setsByMuscleID.map { mapID, sets in
            MuscleUsageDisplayItem(
                id: mapID,
                name: MuscleMapResolver.name(for: mapID),
                sets: sets,
                activity: activityByMuscleID[mapID] ?? Double(sets),
                exercises: exercisesByMuscleID[mapID] ?? []
            )
        }
        .sorted { $0.id < $1.id }
    }

    private var resolvedTotalSets: Int {
        (items ?? [])
            .filter { !MuscleMapResolver.resolveIDs(for: $0.name).isEmpty }
            .reduce(0) { $0 + $1.sets }
    }

    private var statusText: String {
        metadataSegments.joined(separator: ", ")
    }

    private var metadataSegments: [String] {
        if selectedMuscleId != nil {
            return [periodLabel]
        }

        if items == nil {
            return [periodLabel, "Loading weekly muscle activity"]
        }

        if muscleData.isEmpty {
            return [periodLabel, "No muscles trained"]
        }

        let muscleCount = muscleData.count
        let setCount = resolvedTotalSets
        return [
            periodLabel,
            "\(muscleCount) \(muscleCount == 1 ? "muscle" : "muscles")",
            "\(setCount) \(setCount == 1 ? "set" : "sets")"
        ]
    }

    private var weekIdentity: String {
        if let weekStart {
            return Self.weekKeyFormatter.string(from: weekStart)
        }
        return periodLabel
    }

    private var currentWeekButtonAnimation: Animation {
        reduceMotion
            ? .timingCurve(0.23, 1, 0.32, 1, duration: 0.2)
            : .spring(duration: 0.5, bounce: 0.2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
            let cardLayout = stacksMetadata
                ? AnyLayout(VStackLayout(spacing: 0))
                : AnyLayout(ZStackLayout(alignment: .bottom))
            cardLayout {
                TimelineView(.animation(paused: reduceMotion || (revealStartedAt == nil && items != nil))) { context in
                    MuscleDiagramView(
                        items: displayedItems ?? muscleData,
                        weeklyTargets: displayedItems == nil ? weeklyTargets : displayedTargets,
                        gender: gender,
                        isLoading: items == nil,
                        revealTime: revealStartedAt.map {
                            max(0, context.date.timeIntervalSince($0))
                        },
                        loadingTime: items == nil && !reduceMotion ? context.date.timeIntervalSinceReferenceDate : nil,
                        previousItems: previousItems,
                        previousTargets: previousTargets,
                        selectedMuscleId: $selectedMuscleId,
                        isZoomed: $isDiagramZoomed
                    )
                    .padding(isDiagramZoomed ? 0 : diagramPadding)
                    .frame(height: diagramHeight)
                    .offset(y: isDiagramZoomed ? 0 : diagramVerticalOffset)
                    .id(weekIdentity)
                    .transition(.identity)
                    .allowsHitTesting(items != nil)
                    .accessibilityHidden(items == nil)
                }

                if showsMetadata {
                    metadataRow
                        .padding(.bottom, AppTheme.Spacing.standard)
                }
            }
            .frame(height: cardHeight)
            .background {
                AppTheme.surface
                    .opacity(showsCardBackground ? 1 : 0)
            }
            .clipShape(.rect(cornerRadius: 24))
            .animation(.spring(response: 0.3, dampingFraction: 0.86), value: isDiagramZoomed)
            .animation(
                reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.2),
                value: showsCardBackground
            )
            .overlay(alignment: .topLeading) {
                if let onShowCurrentWeek {
                    Button {
                        onShowCurrentWeek()
                    } label: {
                        Label("This week", systemImage: "calendar")
                    }
                    // Match the current-session body map chip scale.
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .frame(height: 30)
                    .modifier(LiquidGlassPillButtonStyle())
                    .buttonStyle(.plain)
                    .padding(.top, AppTheme.Spacing.content)
                    .padding(.leading, AppTheme.Spacing.content)
                    .accessibilityLabel("Show current week body map")
                    .transition(
                        (reduceMotion
                            ? AnyTransition.opacity
                            : .opacity.combined(with: .offset(x: -24)))
                        .animation(currentWeekButtonAnimation)
                    )
                }
            }
            .clipped()

            // Muscle detail container (drawer) below the diagram
            if let selectedId = selectedMuscleId {
                let displayItem = displayItem(for: selectedId)
                
                VStack(alignment: .leading, spacing: AppTheme.Spacing.standard) {
                    // Header
                    HStack {
                        Text(displayItem.name)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                        
                        Spacer()
                        
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                selectedMuscleId = nil
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(AppTheme.secondaryText)
                                .frame(width: 24, height: 24)
                                .background(AppTheme.controlSurface, in: .circle)
                        }
                    }
                    
                    if !displayItem.exercises.isEmpty {
                        // Stats summary
                        HStack(spacing: AppTheme.Spacing.standard) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(displayItem.exercises.count)")
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.primaryText)
                                Text("Exercises")
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(AppTheme.secondarySurface, in: .rect(cornerRadius: 12))
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(displayItem.sets)")
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.primaryText)
                                Text("Total Sets")
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(AppTheme.secondarySurface, in: .rect(cornerRadius: 12))
                        }
                        
                        Text(periodLabel)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .padding(.top, 4)
                        
                        // Exercise list
                        VStack(spacing: 8) {
                            ForEach(displayItem.exercises) { exercise in
                                HStack {
                                    Text(exercise.name)
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .lineLimit(1)
                                    
                                    Spacer()
                                    
                                    Text("\(exercise.sets.formatted(.number.precision(.fractionLength(0...2)))) sets")
                                        .font(.system(size: 12, weight: .medium, design: .rounded))
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(AppTheme.secondarySurface, in: .rect(cornerRadius: 12))
                            }
                        }
                    } else {
                        Text("No exercises for this muscle.")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.secondaryText)
                            .padding(.vertical, 8)
                    }
                }
                .padding(AppTheme.Spacing.content)
                .background(selectedDetailBackground, in: .rect(cornerRadius: 20))
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(.white.opacity(0.64), lineWidth: 1)
                )
                .transition(.asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .opacity
                ))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(
            reduceMotion ? nil : currentWeekButtonAnimation,
            value: onShowCurrentWeek != nil
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Body map, \(statusText)")
        .task(id: dataIdentity) {
            revealStartedAt = nil
            if displayedWeekKey != weekIdentity {
                selectedMuscleId = nil
                isDiagramZoomed = false
            }
            // Preserve the last loaded data and its target-based colors while waiting.
            guard items != nil else { return }
            let shouldReveal = displayedItems == nil
                ? revealsOnAppear
                : displayedWeekKey != weekIdentity
            previousItems = displayedItems
            previousTargets = displayedTargets
            displayedItems = muscleData
            displayedTargets = weeklyTargets
            displayedWeekKey = weekIdentity
            guard shouldReveal, !reduceMotion else { return }
            revealStartedAt = Date()
            do {
                try await Task.sleep(for: .seconds(MuscleReveal.duration))
                revealStartedAt = nil
            } catch {
                // The replacement task owns the next reveal's state.
            }
        }
    }

    private var metadataRow: some View {
        HStack(spacing: 6) {
            ForEach(Array(metadataSegments.enumerated()), id: \.offset) { index, segment in
                if index > 0 {
                    Circle()
                        .fill(AppTheme.secondaryText.opacity(0.55))
                        .frame(width: 3, height: 3)
                        .accessibilityHidden(true)
                }

                Text(segment)
                    .font(
                        .system(
                            size: 12,
                            weight: index == 0 ? .semibold : .medium,
                            design: .rounded
                        )
                    )
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .contentTransition(reduceMotion ? .identity : .opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metadataSegments.joined(separator: ", "))
        .animation(
            reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0),
            value: metadataSegments
        )
    }

    init(
        items: [MuscleUsageSummaryItem]?,
        weeklyTargets: [WeeklyTargetItem]? = nil,
        periodLabel: String = "This week",
        gender: BodyMapGender = .male,
        weekStart: Date? = nil,
        onShowCurrentWeek: (() -> Void)? = nil,
        showsMetadata: Bool = true,
        diagramHeight: CGFloat = 286,
        cardHeight: CGFloat = 292,
        diagramPadding: CGFloat = AppTheme.Spacing.content,
        diagramVerticalOffset: CGFloat = -8,
        showsCardBackground: Bool = true,
        revealsOnAppear: Bool = false,
        stacksMetadata: Bool = false
    ) {
        self.stacksMetadata = stacksMetadata
        self.items = items
        self.weeklyTargets = weeklyTargets
        self.periodLabel = periodLabel
        self.gender = gender
        self.weekStart = weekStart
        self.onShowCurrentWeek = onShowCurrentWeek
        self.showsMetadata = showsMetadata
        self.diagramHeight = diagramHeight
        self.cardHeight = cardHeight
        self.diagramPadding = diagramPadding
        self.diagramVerticalOffset = diagramVerticalOffset
        self.showsCardBackground = showsCardBackground
        self.revealsOnAppear = revealsOnAppear
    }

    private var selectedDetailBackground: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.118, green: 0.122, blue: 0.132, alpha: 1)
                : .white
        })
    }

    private static let weekKeyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = .current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private func displayItem(for id: Int) -> MuscleUsageDisplayItem {
        if let item = muscleData.first(where: { $0.id == id }) {
            return item
        } else {
            return MuscleUsageDisplayItem(
                id: id,
                name: MuscleMapResolver.name(for: id),
                sets: 0,
                activity: 0,
                exercises: []
            )
        }
    }
}

struct MuscleDiagramView: View {
    let items: [MuscleUsageDisplayItem]
    let weeklyTargets: [WeeklyTargetItem]?
    let gender: BodyMapGender
    let isLoading: Bool
    var colorOverrides: [Int: Color]? = nil
    var animatesActivationChanges = false
    var revealTime: Double? = nil
    var loadingTime: Double? = nil
    var previousColors: [Int: Color]? = nil
    var previousItems: [MuscleUsageDisplayItem]? = nil
    var previousTargets: [WeeklyTargetItem]? = nil
    @Environment(\.self) private var colorEnvironment
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @Binding var selectedMuscleId: Int?
    @Binding var isZoomed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Zoom and pan states
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    
    private let minScale: CGFloat = 1.0
    private let maxScale: CGFloat = 4.0
    private let baseContentScale: CGFloat = 0.86
    private var bodyMapBounds: CGRect {
        gender == .female
            ? CGRect(x: 0, y: 0, width: 604, height: 578)
            : CGRect(x: 0, y: 0, width: 533, height: 578)
    }

    private var anatomyHeads: [Path] {
        gender == .female
            ? FemaleMuscleMapSVGRegistry.heads
            : MuscleMapSVGRegistry.heads
    }

    private func anatomyPaths(for muscleID: Int) -> [Path]? {
        gender == .female
            ? FemaleMuscleMapSVGRegistry.musclePaths[muscleID]
            : MuscleMapSVGRegistry.musclePaths[muscleID]
    }

    private var maxSets: Int {
        // Keep a very small amount of activity in the low-intensity tier.
        // Otherwise, one set becomes the weekly maximum and is shown as green.
        max(3, items.map(\.sets).max() ?? 0)
    }

    private var maxActivity: Double {
        max(3, items.map(\.activity).max() ?? 0)
    }

    var body: some View {
        GeometryReader { proxy in
            let scaleX = proxy.size.width / 600.0
            let scaleY = proxy.size.height / 600.0
            let scaleFactor = min(scaleX, scaleY) * baseContentScale
            
            let offsetX = (proxy.size.width - 600.0 * scaleFactor) / 2.0
                + ((600.0 - bodyMapBounds.width) / 2.0 - bodyMapBounds.minX) * scaleFactor
            let offsetY = (proxy.size.height - 600.0 * scaleFactor) / 2.0
                + ((600.0 - bodyMapBounds.height) / 2.0 - bodyMapBounds.minY) * scaleFactor
            
            let transform = CGAffineTransform.identity
                .translatedBy(x: offsetX, y: offsetY)
                .scaledBy(x: scaleFactor, y: scaleFactor)
            
            ZStack(alignment: .topTrailing) {
                ZStack {
                    MuscleDiagramCanvasRepresentable(
                        items: items,
                        weeklyTargets: weeklyTargets,
                        gender: gender,
                        isLoading: isLoading,
                        colorOverrides: colorOverrides,
                        animatesActivationChanges: animatesActivationChanges,
                        revealTime: revealTime,
                        loadingTime: loadingTime,
                        previousColors: previousColors,
                        previousItems: previousItems,
                        previousTargets: previousTargets,
                        selectedMuscleId: selectedMuscleId,
                        reduceMotion: reduceMotion,
                        higherActivityHex: higherActivityHex,
                        colorEnvironment: colorEnvironment,
                        onSelectMuscle: { muscleID in
                            if let muscleID {
                                selectMuscle(muscleID)
                            } else {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    selectedMuscleId = nil
                                }
                            }
                        },
                        onDoubleTap: {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                scale > minScale ? resetZoom() : zoom(to: 2.0, in: proxy.size)
                            }
                        }
                    )
                    .accessibilityHidden(true)

                    // Accessibility elements overlay
                    ForEach(1...17, id: \.self) { muscleID in
                        if let paths = anatomyPaths(for: muscleID) {
                            let isSelected = selectedMuscleId == muscleID
                            let displayItem = items.first(where: { $0.id == muscleID })
                            let combinedBounds = paths.reduce(CGRect.null) { $0.union($1.boundingRect) }
                            let transformedRect = combinedBounds.applying(transform)

                            Color.clear
                                .frame(width: max(1, transformedRect.width), height: max(1, transformedRect.height))
                                .position(x: transformedRect.midX, y: transformedRect.midY)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(MuscleMapResolver.name(for: muscleID))
                                .accessibilityValue(
                                    displayItem.map { "\($0.sets) sets" } ?? "No sets"
                                )
                                .accessibilityAddTraits(
                                    isSelected ? [.isButton, .isSelected] : .isButton
                                )
                                .accessibilityAction {
                                    selectMuscle(muscleID)
                                }
                        }
                    }
                }
                .scaleEffect(scale)
                .offset(offset)

                if scale > minScale {
                    Button {
                        resetZoom()
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)
                            .frame(width: 30, height: 30)
                            .modifier(LiquidGlassPillButtonStyle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 10)
                    .padding(.trailing, 10)
                    .accessibilityLabel("Zoom out body map")
                    .transition(
                        (reduceMotion
                            ? AnyTransition.opacity
                            : .opacity.combined(with: .scale(scale: 0.9)))
                    )
                }
            }
            .contentShape(Rectangle())
            // Leave one-finger drags to the enclosing screen's ScrollView until
            // the diagram has been enlarged. Once zoomed, that same drag pans it.
            .simultaneousGesture(panGesture(in: proxy.size), isEnabled: scale > minScale)
            .simultaneousGesture(magnificationGesture(in: proxy.size))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
    }

    private func scaledPath(_ path: Path, waveScale: Double) -> Path {
        let center = CGPoint(x: path.boundingRect.midX, y: path.boundingRect.midY)
        return path.applying(
            CGAffineTransform(translationX: center.x, y: center.y)
                .scaledBy(x: waveScale, y: waveScale)
                .translatedBy(x: -center.x, y: -center.y)
        )
    }

    private func selectMuscle(_ muscleID: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            selectedMuscleId = selectedMuscleId == muscleID ? nil : muscleID
        }
    }
    
    private func panGesture(in size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > minScale else { return }
                
                offset = clampedOffset(
                    CGSize(
                        width: lastOffset.width + value.translation.width,
                        height: lastOffset.height + value.translation.height
                    ),
                    in: size
                )
            }
            .onEnded { _ in
                lastOffset = offset
            }
    }
    
    private func magnificationGesture(in size: CGSize) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                setScale(lastScale * value, in: size)
            }
            .onEnded { _ in
                lastScale = scale
                
                if scale < 1.1 {
                    resetZoom()
                }
            }
    }
    
    private func zoom(to value: CGFloat, in size: CGSize) {
        setScale(value, in: size)
        lastScale = scale
    }
    
    private func resetZoom() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            scale = minScale
            lastScale = minScale
            offset = .zero
            lastOffset = .zero
            isZoomed = false
        }
    }
    
    private func setScale(_ value: CGFloat, in size: CGSize) {
        scale = min(max(value, minScale), maxScale)
        offset = clampedOffset(offset, in: size)
        lastOffset = offset
        isZoomed = scale > minScale
    }
    
    private func clampedOffset(_ proposed: CGSize, in size: CGSize) -> CGSize {
        guard scale > minScale else { return .zero }
        
        let maxOffsetW = (size.width * (scale - minScale)) / 2.0
        let maxOffsetH = (size.height * (scale - minScale)) / 2.0
        
        return CGSize(
            width: min(max(proposed.width, -maxOffsetW), maxOffsetW),
            height: min(max(proposed.height, -maxOffsetH), maxOffsetH)
        )
    }

    private var bodyColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.34, green: 0.37, blue: 0.43, alpha: 1)
                : UIColor(red: 0.933, green: 0.945, blue: 0.949, alpha: 1) // #EEF1F2
        })
    }

    private func colorForMuscle(_ id: Int) -> Color {
        if let color = colorOverrides?[id] {
            return color
        }

        return colorForMuscle(id, items: items, weeklyTargets: weeklyTargets)
    }

    private func colorForMuscle(
        _ id: Int,
        items: [MuscleUsageDisplayItem],
        weeklyTargets: [WeeklyTargetItem]?
    ) -> Color {
        guard let item = items.first(where: { $0.id == id }),
              item.sets > 0 else {
            return bodyColor
        }

        let ratio: Double
        if let targetSets = MuscleMapTargetResolver.targetSets(
            for: id,
            from: weeklyTargets
        ) {
            ratio = Double(item.sets) / targetSets
        } else if weeklyTargets != nil {
            // A disabled or temporarily unavailable category goal should not
            // make this muscle relative to unrelated muscles again.
            ratio = 0
        } else {
            // Community maps do not include the other user's private goals.
            // Preserve the activity-relative display for those callers.
            ratio = item.activity / max(3, items.map(\.activity).max() ?? 0)
        }

        // This is intentionally continuous: `activity` is the completed set
        // count weighted by each exercise's activation percentage, so a
        // second set (or a stronger activation) visibly deepens the color.
        let normalizedRatio = min(max(ratio, 0), 1)
        return interpolatedActivityColor(at: normalizedRatio)
    }

    private func interpolatedActivityColor(at ratio: Double) -> Color {
        ActivityColorSettings.bodyMapColor(at: ratio, from: higherActivityHex)
    }
}

private enum MuscleMapTargetResolver {
    // Category targets are shared evenly by the anatomical regions represented
    // on the map. Each region is still scored only with its own completed sets.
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
        from weeklyTargets: [WeeklyTargetItem]?
    ) -> Double? {
        guard let category = categoryByMuscleID[muscleID],
              let regionCount = regionCountByCategory[category],
              let target = weeklyTargets?.first(where: {
                  normalize($0.id) != "all"
                      && (normalize($0.id) == category || normalize($0.name) == category)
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

struct MuscleUsageDisplayItem: Identifiable {
    let id: Int
    let name: String
    let sets: Int
    let activity: Double
    let exercises: [MuscleUsageExerciseSummary]
}

enum MuscleMapResolver {
    private static let muscleMap: [Int: String] = [
        1: "Lower Chest",
        2: "Upper Chest",
        3: "Triceps",
        4: "Front Delts",
        5: "Side Delts",
        6: "Biceps",
        7: "Lats",
        8: "Rear Delts",
        9: "Forearms",
        10: "Abs",
        11: "Obliques",
        12: "Hamstrings",
        13: "Quadriceps",
        14: "Glutes",
        15: "Traps",
        16: "Calves",
        17: "Lower Back",
    ]

    private static let aliases: [String: String] = [
        "back": "lats",
        "lat": "lats",
        "latissimus dorsi": "lats",
        "quad": "quadriceps",
        "quads": "quadriceps",
        "glute": "glutes",
        "gluteus": "glutes",
        "calf": "calves",
        "calfs": "calves",
        "gastrocnemius": "calves",
        "soleus": "calves",
        "abdominals": "abs",
        "oblique": "obliques",
        "upper-chest": "upper chest",
        "lower-back": "lower back",
        "erector spinae": "lower back",
        "front deltoids": "front delts",
        "anterior deltoids": "front delts",
        "anterior delts": "front delts",
        "side deltoids": "side delts",
        "lateral deltoids": "side delts",
        "lateral delts": "side delts",
        "rear deltoids": "rear delts",
        "posterior deltoids": "rear delts",
        "posterior delts": "rear delts",
    ]

    private static let categoryMap: [String: [Int]] = [
        "chest": [1, 2],
        "shoulder": [4, 5, 8],
        "shoulders": [4, 5, 8],
        "back": [7, 15, 17],
        "core": [10, 11],
        "abs core": [10, 11],
        "upper legs": [12, 13, 14],
        "legs": [12, 13, 14, 16],
        "arms": [3, 6, 9],
    ]

    private static let idByName: [String: Int] = muscleMap.reduce(into: [:]) { result, entry in
        result[normalize(entry.value)] = entry.key
    }

    static func resolveIDs(for name: String) -> [Int] {
        let normalized = normalize(name)
        if let categoryIDs = categoryMap[normalized] {
            return categoryIDs
        }

        let canonical = aliases[normalized] ?? normalized
        return idByName[canonical].map { [$0] } ?? []
    }

    static func resolveID(for name: String) -> Int? {
        resolveIDs(for: name).first
    }

    static func name(for id: Int) -> String {
        muscleMap[id] ?? "Muscle \(id)"
    }

    private static func normalize(_ name: String) -> String {
        name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .joined(separator: " ")
    }
}

struct MuscleDiagramCanvasRepresentable: UIViewRepresentable {
    let items: [MuscleUsageDisplayItem]
    let weeklyTargets: [WeeklyTargetItem]?
    let gender: BodyMapGender
    let isLoading: Bool
    let colorOverrides: [Int: Color]?
    let animatesActivationChanges: Bool
    let revealTime: Double?
    let loadingTime: Double?
    let previousColors: [Int: Color]?
    let previousItems: [MuscleUsageDisplayItem]?
    let previousTargets: [WeeklyTargetItem]?
    let selectedMuscleId: Int?
    let reduceMotion: Bool
    let higherActivityHex: String
    let colorEnvironment: EnvironmentValues
    let onSelectMuscle: (Int?) -> Void
    let onDoubleTap: () -> Void

    func makeUIView(context: Context) -> MuscleDiagramCanvasView {
        let view = MuscleDiagramCanvasView()
        updateView(view)
        return view
    }

    func updateUIView(_ view: MuscleDiagramCanvasView, context: Context) {
        updateView(view)
    }

    private func updateView(_ view: MuscleDiagramCanvasView) {
        view.items = items
        view.weeklyTargets = weeklyTargets
        view.gender = gender
        view.isLoading = isLoading
        view.colorOverrides = colorOverrides
        view.animatesActivationChanges = animatesActivationChanges
        view.revealTime = revealTime
        view.loadingTime = loadingTime
        view.previousColors = previousColors
        view.previousItems = previousItems
        view.previousTargets = previousTargets
        view.selectedMuscleId = selectedMuscleId
        view.reduceMotion = reduceMotion
        view.higherActivityHex = higherActivityHex
        view.colorEnvironment = colorEnvironment
        view.onSelectMuscle = onSelectMuscle
        view.onDoubleTap = onDoubleTap
        view.setNeedsDisplay()
    }
}

final class MuscleDiagramCanvasView: UIView {
    var items: [MuscleUsageDisplayItem] = []
    var weeklyTargets: [WeeklyTargetItem]? = nil
    var gender: BodyMapGender = .male
    var isLoading: Bool = false
    var colorOverrides: [Int: Color]? = nil
    var animatesActivationChanges: Bool = false
    var revealTime: Double? = nil
    var loadingTime: Double? = nil
    var previousColors: [Int: Color]? = nil
    var previousItems: [MuscleUsageDisplayItem]? = nil
    var previousTargets: [WeeklyTargetItem]? = nil
    var selectedMuscleId: Int? = nil
    var reduceMotion: Bool = false
    var higherActivityHex: String = ActivityColorSettings.defaultHigherHex
    var colorEnvironment: EnvironmentValues = EnvironmentValues()
    var onSelectMuscle: ((Int?) -> Void)?
    var onDoubleTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _: UITraitCollection) in
            // UIKit delivers trait changes on the main thread; the handler
            // itself is nonisolated, so re-enter the main actor explicitly.
            MainActor.assumeIsolated {
                self.setNeedsDisplay()
            }
        }

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(singleTap)
        addGestureRecognizer(doubleTap)
    }

    @objc private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        let transform = currentTransform()

        var tappedMuscleID: Int? = nil
        for muscleID in 1...17 {
            guard let paths = (gender == .female
                ? FemaleMuscleMapSVGRegistry.musclePaths[muscleID]
                : MuscleMapSVGRegistry.musclePaths[muscleID]) else { continue }
            for path in paths {
                let transformedPath = path.applying(transform)
                if transformedPath.contains(point) {
                    tappedMuscleID = muscleID
                    break
                }
            }
            if tappedMuscleID != nil { break }
        }
        onSelectMuscle?(tappedMuscleID)
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        onDoubleTap?()
    }

    private func currentTransform() -> CGAffineTransform {
        let bodyMapBounds: CGRect = gender == .female
            ? CGRect(x: 0, y: 0, width: 604, height: 578)
            : CGRect(x: 0, y: 0, width: 533, height: 578)

        let scaleX = bounds.width / 600.0
        let scaleY = bounds.height / 600.0
        let scaleFactor = min(scaleX, scaleY) * 0.86

        let offsetX = (bounds.width - 600.0 * scaleFactor) / 2.0
            + ((600.0 - bodyMapBounds.width) / 2.0 - bodyMapBounds.minX) * scaleFactor
        let offsetY = (bounds.height - 600.0 * scaleFactor) / 2.0
            + ((600.0 - bodyMapBounds.height) / 2.0 - bodyMapBounds.minY) * scaleFactor

        return CGAffineTransform.identity
            .translatedBy(x: offsetX, y: offsetY)
            .scaledBy(x: scaleFactor, y: scaleFactor)
    }

    private func scaledPath(_ path: Path, waveScale: Double) -> Path {
        let center = CGPoint(x: path.boundingRect.midX, y: path.boundingRect.midY)
        return path.applying(
            CGAffineTransform(translationX: center.x, y: center.y)
                .scaledBy(x: waveScale, y: waveScale)
                .translatedBy(x: -center.x, y: -center.y)
        )
    }

    private func colorForMuscle(
        _ id: Int,
        items: [MuscleUsageDisplayItem],
        weeklyTargets: [WeeklyTargetItem]?,
        bodyColor: Color
    ) -> Color {
        guard let item = items.first(where: { $0.id == id }),
              item.sets > 0 else {
            return bodyColor
        }

        let ratio: Double
        if let targetSets = MuscleMapTargetResolver.targetSets(
            for: id,
            from: weeklyTargets
        ) {
            ratio = Double(item.sets) / targetSets
        } else if weeklyTargets != nil {
            ratio = 0
        } else {
            ratio = item.activity / max(3, items.map(\.activity).max() ?? 0)
        }

        let normalizedRatio = min(max(ratio, 0), 1)
        return ActivityColorSettings.bodyMapColor(at: normalizedRatio, from: higherActivityHex)
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        guard bounds.width > 0, bounds.height > 0 else { return }

        let bodyMapBounds: CGRect = gender == .female
            ? CGRect(x: 0, y: 0, width: 604, height: 578)
            : CGRect(x: 0, y: 0, width: 533, height: 578)

        let transform = currentTransform()

        let isDark = traitCollection.userInterfaceStyle == .dark
        let resolvedBodyUIColor = isDark
            ? UIColor(red: 0.34, green: 0.37, blue: 0.43, alpha: 1)
            : UIColor(red: 0.933, green: 0.945, blue: 0.949, alpha: 1)
        let bodyColorSwiftUI = Color(uiColor: resolvedBodyUIColor)

        // Draw heads
        let heads = gender == .female ? FemaleMuscleMapSVGRegistry.heads : MuscleMapSVGRegistry.heads
        for head in heads {
            let state = MuscleReveal.state(time: revealTime, muscleID: 0, stagger: 0)
            let waveScale = reduceMotion ? 1.0 : state.scale
            let transformedHead = scaledPath(head.applying(transform), waveScale: waveScale)
            let headAlpha = (selectedMuscleId != nil ? 0.4 : 1.0) * (reduceMotion ? 1.0 : CGFloat(state.opacity))

            context.saveGState()
            context.setFillColor(resolvedBodyUIColor.withAlphaComponent(headAlpha).cgColor)
            context.addPath(transformedHead.cgPath)
            context.fillPath()
            context.restoreGState()
        }

        // Draw muscles 1...17
        let goldColor = UIColor(red: 1, green: 0.843, blue: 0, alpha: 1)
        let isAnySelected = selectedMuscleId != nil
        let baseAlpha: CGFloat = isAnySelected ? 0.4 : 1.0

        for muscleID in 1...17 {
            guard let paths = (gender == .female
                ? FemaleMuscleMapSVGRegistry.musclePaths[muscleID]
                : MuscleMapSVGRegistry.musclePaths[muscleID]) else { continue }

            let isSelected = selectedMuscleId == muscleID
            let opacity: CGFloat = isSelected ? 1.0 : baseAlpha

            let baseColor: Color
            if let overrideColor = colorOverrides?[muscleID] {
                baseColor = overrideColor
            } else {
                baseColor = colorForMuscle(muscleID, items: items, weeklyTargets: weeklyTargets, bodyColor: bodyColorSwiftUI)
            }

            for (pathIdx, sourcePath) in paths.enumerated() {
                let stagger = min(0.21, Double(paths.filter {
                    $0.boundingRect.midY < sourcePath.boundingRect.midY - 1
                    && ($0.boundingRect.midX < bodyMapBounds.midX) == (sourcePath.boundingRect.midX < bodyMapBounds.midX)
                }.count) * 0.03)

                let neutralColor: Color
                if let prev = previousColors?[muscleID] {
                    neutralColor = prev
                } else if let prevItems = previousItems {
                    neutralColor = colorForMuscle(muscleID, items: prevItems, weeklyTargets: previousTargets, bodyColor: bodyColorSwiftUI)
                } else {
                    neutralColor = baseColor
                }

                let state = MuscleReveal.state(
                    time: reduceMotion ? nil : revealTime,
                    muscleID: muscleID,
                    stagger: stagger,
                    neutralColor: neutralColor,
                    accentColor: baseColor,
                    environment: colorEnvironment
                )

                let waveScale = reduceMotion ? 1.0 : state.scale
                let transformedPath = scaledPath(sourcePath.applying(transform), waveScale: waveScale)
                let fillColor = isSelected ? goldColor : UIColor(state.color)
                let finalAlpha = opacity * (reduceMotion ? 1.0 : CGFloat(state.opacity))

                context.saveGState()
                context.setFillColor(fillColor.withAlphaComponent(finalAlpha).cgColor)
                context.addPath(transformedPath.cgPath)
                context.fillPath()

                if let loadingTime {
                    let highlight = MuscleReveal.loadingHighlight(
                        time: loadingTime,
                        verticalPosition: sourcePath.boundingRect.midY / bodyMapBounds.height,
                        muscleID: muscleID,
                        segment: pathIdx
                    )
                    if highlight > 0.001 {
                        context.setFillColor(UIColor.white.withAlphaComponent(CGFloat(highlight)).cgColor)
                        context.addPath(transformedPath.cgPath)
                        context.fillPath()
                    }
                }
                context.restoreGState()
            }
        }
    }
}

// Reveal timeline ported from BodyMapExploration; colors resolve from real week activity.
enum MuscleReveal {
    static let duration = 1.04
    static let neutral = Color(red: 230 / 255, green: 230 / 255, blue: 230 / 255)
    private static let delays: [Int: Double] = [
        0: 0, 1: 0.26, 2: 0.07, 3: 0.19, 4: 0.12, 5: 0.14,
        6: 0.22, 7: 0.24, 8: 0.16, 9: 0.26, 10: 0.28,
        11: 0.30, 12: 0.45, 13: 0.42, 14: 0.38, 15: 0.18,
        16: 0.52, 17: 0.39
    ]
    struct State {
        let scale: Double
        let opacity: Double
        let color: Color
    }

    static func state(
        time: Double?,
        muscleID: Int,
        stagger: Double,
        duration: Double = MuscleReveal.duration,
        compression: Double = 0.4,
        overshoot: Double = 0.07,
        neutralColor: Color = neutral,
        accentColor: Color = Color(red: 157.0 / 255, green: 145.0 / 255, blue: 1),
        environment: EnvironmentValues = EnvironmentValues()
    ) -> State {
        guard let time else { return State(scale: 1, opacity: 1, color: accentColor) }
        let delay = min(0.7, (delays[muscleID] ?? 0) + stagger)
        let shockwaveDuration = 0.56
        let progress = min(1, max(0, (time / max(duration, 0.001) * 1.26 - delay) / shockwaveDuration))
        let scale = interpolate(progress, values: [1, 1 - compression, 1 + overshoot, 1 - compression * 0.04, 1])
        let colorProgress = interpolate(progress, values: [0, 0.3, 0.75, 0.94, 1])
        let base = neutralColor.resolve(in: environment)
        let accent = accentColor.resolve(in: environment)
        let mix = Float(colorProgress)
        let color = Color(
            red: Double(base.red + (accent.red - base.red) * mix),
            green: Double(base.green + (accent.green - base.green) * mix),
            blue: Double(base.blue + (accent.blue - base.blue) * mix)
        )
        return State(scale: scale, opacity: 1 - abs(1 - scale), color: color)
    }

    // A narrow, smooth light travels down the anatomy, offset across segments.
    static func loadingHighlight(time: Double, verticalPosition: Double, muscleID: Int, segment: Int) -> Double {
        let phase = time / 1.6 - verticalPosition * 0.65
            - Double(muscleID % 3) * 0.06 - Double(segment % 2) * 0.04
        let wave = max(0, cos(phase * 2 * .pi))
        return pow(wave, 6) * 0.42
    }

    private static func interpolate(_ progress: Double, values: [Double]) -> Double {
        let stops = [0.0, 0.28, 0.58, 0.78, 1.0]
        for index in 1..<stops.count where progress <= stops[index] {
            let fraction = (progress - stops[index - 1]) / (stops[index] - stops[index - 1])
            return values[index - 1] + (values[index] - values[index - 1]) * fraction
        }
        return values[values.count - 1]
    }
}
