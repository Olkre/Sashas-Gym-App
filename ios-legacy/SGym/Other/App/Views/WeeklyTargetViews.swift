import PostHog
import SwiftUI

struct WeeklyTargetSection: View {
    let items: [WeeklyTargetItem]
    let exercises: [Exercise]
    let authToken: String?
    let refresh: () async -> Void

    @Namespace private var cardNamespace
    @State private var isExpanded = false
    @State private var isTransitioning = false
    @State private var isCustomizing = false
    @State private var selectedCategory: WeeklyTargetItem?

    private let expansionAnimation = Animation.smooth(duration: 0.36, extraBounce: 0.04)

    private var sortedItems: [WeeklyTargetItem] {
        WeeklyTargetOrdering.sorted(items)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
            HStack {
                Button { toggleExpansion() } label: {
                    HStack(spacing: AppTheme.Spacing.related) {
                        Text("This week's target").font(.headline)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Button("Customize") { isCustomizing = true }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, AppTheme.Spacing.content).padding(.vertical, AppTheme.Spacing.related)
                    .modifier(LiquidGlassPillButtonStyle())
                    .buttonStyle(.plain)
            }

            if sortedItems.isEmpty {
                Text("Set weekly targets to track your training across each muscle group.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AppTheme.Spacing.content)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            } else if isExpanded {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 4),
                        GridItem(.flexible())
                    ],
                    spacing: 4
                ) {
                    ForEach(sortedItems) { item in
                        Button {
                            openCategorySheet(for: item)
                        } label: {
                            WeeklyTargetCard(item: item, useLiquidGlass: !isTransitioning, isCompact: false)
                                .matchedGeometryEffect(id: item.id, in: cardNamespace)
                        }
                        .buttonStyle(.plain)
                        .disabled(item.id == "all")
                    }
                }
                .transition(.opacity)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 4) {
                        ForEach(sortedItems) { item in
                            Button {
                                openCategorySheet(for: item)
                            } label: {
                                WeeklyTargetCard(item: item, useLiquidGlass: !isTransitioning, isCompact: true)
                                    .frame(width: 154)
                                    .matchedGeometryEffect(id: item.id, in: cardNamespace)
                            }
                            .buttonStyle(.plain)
                            .disabled(item.id == "all")
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, AppTheme.Spacing.screen, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .padding(.horizontal, -AppTheme.Spacing.screen)
                .transition(.opacity)
            }
        }
        .animation(expansionAnimation, value: isExpanded)
        .sheet(isPresented: $isCustomizing, onDismiss: { Task { await refresh() } }) {
            WeeklyTargetCustomizeView(authToken: authToken)
        }
        .sheet(item: $selectedCategory) { category in
            WeeklyCategoryActivitySheet(
                target: category,
                authToken: authToken,
                exercises: exercises,
                weeklyTargets: items
            )
        }
    }

    private func openCategorySheet(for item: WeeklyTargetItem) {
        guard item.id != "all" else { return }
        selectedCategory = item
    }

    private func toggleExpansion() {
        isTransitioning = true

        withAnimation(expansionAnimation) {
            isExpanded.toggle()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) {
            isTransitioning = false
        }
    }
}

struct WeeklyTargetCard: View {
    let item: WeeklyTargetItem
    var useLiquidGlass: Bool = true
    var isCompact: Bool = true
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.compact) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    titleWithDate(compactLastSetText)
                        .layoutPriority(1)
                    Spacer()
                    HStack(spacing: 0) {
                        Text("\(item.currentSets)")
                            .foregroundStyle(AppTheme.primaryText)
                        Text("/\(item.targetSets)")
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 42, alignment: .trailing)
                    .accessibilityLabel("\(item.currentSets) of \(item.targetSets) sets")
                }
            }

            GeometryReader { proxy in
                let count = max(1, min(item.targetSets, item.id == "all" ? 20 : 12))
                let spacing: CGFloat = 2
                let width = max(3, (proxy.size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
                let filledCount = filledSegments(count)
                HStack(spacing: spacing) {
                    ForEach(0..<count, id: \.self) { index in
                        progressSegment(
                            isFilled: index < filledCount,
                            shadeOpacity: shadeOpacity(for: index, filledCount: filledCount),
                            width: width,
                            isFirst: index == 0,
                            isLast: index == count - 1,
                            useLiquidGlass: useLiquidGlass
                        )
                    }
                }
            }
            .frame(height: 20)
        }
        .padding(.horizontal, AppTheme.Spacing.standard)
        .padding(.vertical, AppTheme.Spacing.standard)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private func titleWithDate(_ dateText: String) -> some View {
        HStack(spacing: 4) {
            Text(displayedName)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            if !dateText.isEmpty {
                Text(dateText)
                    .font(.system(
                        size: dateText == "Today" ? 12 : 13,
                        weight: .regular,
                        design: .rounded
                    ))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var displayedName: String {
        guard isCompact, item.name == "Upper Legs" else { return item.name }
        return "Legs"
    }

    @ViewBuilder
    private func progressSegment(
        isFilled: Bool,
        shadeOpacity: Double,
        width: CGFloat,
        isFirst: Bool,
        isLast: Bool,
        useLiquidGlass: Bool
    ) -> some View {
        let shape = segmentShape(isFirst: isFirst, isLast: isLast, width: width)

        if isFilled, useLiquidGlass, #available(iOS 26, *) {
            shape
                .fill(.clear)
                .frame(width: width, height: 20)
                .glassEffect(
                    .regular.tint(progressColor),
                    in: shape
                )
                .overlay {
                    shape.fill(Color.black.opacity(shadeOpacity))
                }
        } else {
            ZStack {
                shape
                    .fill(isFilled ? progressColor : Color.secondary.opacity(0.28))
                if isFilled {
                    shape.fill(Color.black.opacity(shadeOpacity))
                }
            }
                .frame(width: width, height: 20)
        }
    }

    private func segmentShape(isFirst: Bool, isLast: Bool, width: CGFloat) -> UnevenRoundedRectangle {
        let innerRadius = min(5, max(2, width * 0.2))
        let outerRadius = min(8, max(innerRadius, width * 0.4))

        return UnevenRoundedRectangle(
            cornerRadii: .init(
                topLeading: isFirst ? outerRadius : innerRadius,
                bottomLeading: isFirst ? outerRadius : innerRadius,
                bottomTrailing: isLast ? outerRadius : innerRadius,
                topTrailing: isLast ? outerRadius : innerRadius
            ),
            style: .continuous
        )
    }

    private func shadeOpacity(for index: Int, filledCount: Int) -> Double {
        switch filledCount - index {
        case 1: return 0.35
        case 2: return 0.25
        case 3: return 0.15
        default: return 0
        }
    }

    private func filledSegments(_ count: Int) -> Int {
        guard item.targetSets > 0 else { return 0 }
        return min(count, Int((Double(item.currentSets) / Double(item.targetSets) * Double(count)).rounded(.up)))
    }

    private var progressColor: Color {
        let ratio = item.targetSets > 0 ? Double(item.currentSets) / Double(item.targetSets) : 0
        if !ActivityColorSettings.isDefaultColor(higherActivityHex) {
            let shade = 0.82 + min(max(ratio, 0), 1) * 0.18
            return ActivityColorSettings.bodyMapColor(at: shade, from: higherActivityHex)
        }
        if ratio >= 1 { return .green }
        if ratio < 0.33 { return .orange }
        if ratio < 0.55 { return .purple }
        if ratio < 0.8 { return .blue }
        return .cyan
    }

    private var lastSetText: String {
        guard let date = item.lastTrainedDate else { return "" }
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        let daysAgo = max(1, Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 1)
        return "\(daysAgo)d ago"
    }

    private var compactLastSetText: String {
        if isCompact, let date = item.lastTrainedDate,
           Calendar.current.isDateInYesterday(date) {
            return "1d"
        }
        return lastSetText.hasSuffix(" ago") ? String(lastSetText.dropLast(4)) : lastSetText
    }
}

private struct WeeklyTargetCustomizeView: View {
    @Environment(\.dismiss) private var dismiss
    let authToken: String?
    @State private var goals: [MuscleGoal] = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Weekly set targets") {
                    ForEach($goals) { $goal in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(goal.name).font(.headline)
                                if !goal.description.isEmpty { Text(goal.description).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Stepper("\(goal.targetSets)", value: $goal.targetSets, in: 0...40)
                                .fixedSize()
                        }
                    }
                }
            }
            .overlay { if isLoading { ProgressView() } }
            .navigationTitle("Customize Targets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(isLoading || isSaving)
                }
            }
            .task { await load() }
            .alert("Couldn’t update targets", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func load() async {
        guard let authToken else { isLoading = false; return }
        do {
            goals = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).query(
                path: "goals:muscleGoals", args: ConvexEmptyArgs(), authToken: authToken, as: [MuscleGoal].self
            )
        } catch { errorMessage = error.localizedDescription }
        isLoading = false
    }

    private func save() async {
        guard let authToken else { return }
        isSaving = true
        do {
            let _: ConvexOKResponse = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).mutation(
                path: "goals:setMuscleGoals",
                args: SetMuscleGoalsArgs(goals: goals.map { MuscleGoalUpdate(categoryId: $0.categoryId, targetSets: $0.targetSets) }),
                authToken: authToken,
                as: ConvexOKResponse.self
            )
            PostHogSDK.shared.capture(
                "weekly_targets_updated",
                properties: ["target_category_count": goals.count]
            )
            dismiss()
        } catch { errorMessage = error.localizedDescription; isSaving = false }
    }
}
