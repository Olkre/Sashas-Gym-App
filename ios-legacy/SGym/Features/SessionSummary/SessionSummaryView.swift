import SwiftUI

struct SessionSummaryData: Identifiable {
    let id = UUID()
    let title: String
    let endedAt: Date
    let duration: TimeInterval
    let exerciseCount: Int
    let setCount: Int
    let plannedSetCount: Int
    let volume: Double
    let newExerciseNames: [String]
    let personalRecordNames: [String]
    let buddyName: String?
    let muscleUsage: [MuscleUsageSummaryItem]

    var effectiveness: Int {
        guard plannedSetCount > 0 else { return 0 }
        return min(100, Int((Double(setCount) / Double(plannedSetCount) * 100).rounded()))
    }

    var durationText: String {
        let minutes = max(0, Int(duration / 60))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    var volumeText: String {
        if volume >= 1000 {
            return String(format: "%.1fk", volume / 1000)
        }
        return String(format: "%.0f", volume)
    }
}

struct SessionSummaryView: View {
    let summary: SessionSummaryData
    let done: () -> Void
    var restart: () -> Void = {}
    var isRestartEnabled = true
    var embedsInNavigationStack = true

    @AppStorage("SashasGym.bodyMapGender") private var bodyMapGender = "male"

    var body: some View {
        if embedsInNavigationStack {
            NavigationStack {
                content
            }
        } else {
            content
        }
    }

    private var content: some View {
        ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    bodyMap
                    metricGrid
                    if !summary.muscleUsage.isEmpty {
                        muscleCategoryCard
                    }

                    if !summary.personalRecordNames.isEmpty {
                        insightCard(
                            icon: "trophy.fill",
                            tint: Color(red: 0.95, green: 0.58, blue: 0.18),
                            title: summary.personalRecordNames.count == 1 ? "New personal best" : "Personal bests",
                            message: summary.personalRecordNames.joined(separator: ", ")
                        )
                    }

                    if !summary.newExerciseNames.isEmpty {
                        insightCard(
                            icon: "sparkles",
                            tint: Color(red: 0.44, green: 0.55, blue: 0.95),
                            title: summary.newExerciseNames.count == 1 ? "New exercise unlocked" : "New exercises unlocked",
                            message: summary.newExerciseNames.joined(separator: ", ")
                        )
                    }

                    effectivenessCard

                    Button(action: restart) {
                        Label("Restart Session", systemImage: "arrow.clockwise")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .glassEffect(.regular.tint(AppTheme.accent.opacity(0.14)).interactive(), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isRestartEnabled)
                    .padding(.top, 4)

                    if let buddyName = summary.buddyName {
                        insightCard(
                            icon: "person.2.fill",
                            tint: Color(red: 0.32, green: 0.68, blue: 0.57),
                            title: "You had company",
                            message: "\(buddyName) was training around the same time with a similar session."
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
            .background(AppTheme.dashboardBackground.ignoresSafeArea())
            .navigationBarBackButtonHidden()
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        done()
                    }
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                }
            }
    }

    private var bodyMap: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Muscles trained")
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)
            MuscleMapCardView(
                items: summary.muscleUsage,
                weeklyTargets: nil,
                periodLabel: "This session",
                gender: BodyMapGender(profileValue: bodyMapGender),
                weekStart: nil,
                onShowCurrentWeek: nil,
                showsMetadata: false,
                diagramHeight: 250,
                cardHeight: 266,
                diagramPadding: 10,
                showsCardBackground: true,
                revealsOnAppear: true
            )
            .id(summary.id)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Circle()
                    .fill(.clear)
                    .glassEffect(
                        .regular.tint(Color(red: 0.77, green: 0.91, blue: 0.84)),
                        in: .circle
                    )
                    .frame(width: 68, height: 68)
                Image(systemName: "checkmark")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Color(red: 0.16, green: 0.45, blue: 0.34))
            }
            Text("Nice work.")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .tracking(-0.8)
                .foregroundStyle(AppTheme.primaryText)
            Text(summary.title.isEmpty ? "Workout complete" : summary.title)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.secondaryText)
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private var metricGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 12),
                GridItem(.flexible())
            ],
            spacing: 12
        ) {
            metric("clock.fill", value: summary.durationText, label: "Duration", tint: .blue)
            metric("figure.strengthtraining.traditional", value: "\(summary.exerciseCount)", label: "Exercises", tint: .orange)
            metric("square.stack.3d.up.fill", value: "\(summary.setCount)", label: "Sets", tint: .purple)
            metric("scalemass.fill", value: "\(summary.volumeText) lb", label: "Volume", tint: .green)
        }
    }

    private func metric(_ icon: String, value: String, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 25, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var muscleCategoryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Muscle categories")
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), alignment: .leading),
                    GridItem(.flexible(), alignment: .leading)
                ],
                alignment: .leading,
                spacing: 12
            ) {
                ForEach(summary.muscleUsage) { category in
                    HStack(spacing: 10) {
                        Text("\(category.sets)")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.accent)
                            .frame(minWidth: 28, alignment: .leading)
                        Text(category.name)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(18)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var effectivenessCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Session effectiveness", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Spacer()
                Text("\(summary.effectiveness)%")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.accent)
            }
            GeometryReader { proxy in
                Capsule()
                    .fill(AppTheme.skeletonFillSubtle)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(AppTheme.accent)
                            .frame(width: proxy.size.width * CGFloat(summary.effectiveness) / 100)
                    }
            }
            .frame(height: 9)
            Text("Based on \(summary.setCount) completed sets out of \(summary.plannedSetCount) planned.")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.secondaryText)
        }
        .padding(18)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func insightCard(icon: String, tint: Color, title: String, message: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                Text(message)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
