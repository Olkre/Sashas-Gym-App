import SwiftUI

struct ExerciseActivationMapCard: View {
    let activations: [ExerciseActivation]
    var showsActivationSummary = true
    var diagramHeight: CGFloat = 286
    var cardHeight: CGFloat = 292
    var isLoading = false
    var revealsOnAppear = false
    var revealToken = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealStartedAt: Date?
    @State private var previousColors: [Int: Color]?
    @State private var hasAppeared = false
    @State private var displayedRevealToken = 0

    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @AppStorage("SashasGym.bodyMapGender") private var bodyMapGender = "male"
    @State private var selectedMuscleID: Int?
    @State private var isDiagramZoomed = false

    private var gender: BodyMapGender {
        BodyMapGender(profileValue: bodyMapGender)
    }

    private var mappedActivations: [Int: ExerciseActivation] {
        activations.reduce(into: [:]) { result, activation in
            for mapID in mapIDs(for: activation.muscleName, gender: gender) {
                if let existing = result[mapID],
                   existing.activationPercent >= activation.activationPercent {
                    continue
                }
                result[mapID] = activation
            }
        }
    }

    private var mapItems: [MuscleUsageDisplayItem] {
        mappedActivations
            .map { mapID, activation in
                MuscleUsageDisplayItem(
                    id: mapID,
                    name: MuscleMapResolver.name(for: mapID),
                    sets: Int(activation.activationPercent.rounded()),
                    activity: activation.activationPercent / 100,
                    exercises: []
                )
            }
            .sorted { $0.id < $1.id }
    }

    private var muscleColors: [Int: Color] {
        mappedActivations.mapValues { activationMapColor(for: $0.activationPercent) }
    }

    var body: some View {
        if activations.isEmpty && !isLoading && !revealsOnAppear {
            VStack(alignment: .leading, spacing: 4) {
                Text("No activation map yet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text("Edit this exercise to add activated muscles.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            VStack(spacing: 0) {
                TimelineView(.animation(paused: reduceMotion || (!isLoading && revealStartedAt == nil))) { context in
                    MuscleDiagramView(
                        items: mapItems,
                        weeklyTargets: nil,
                        gender: gender,
                        isLoading: isLoading,
                        colorOverrides: muscleColors,
                        animatesActivationChanges: true,
                        revealTime: revealStartedAt.map { max(0, context.date.timeIntervalSince($0)) },
                        loadingTime: isLoading && !reduceMotion ? context.date.timeIntervalSinceReferenceDate : nil,
                        previousColors: previousColors,
                        selectedMuscleId: $selectedMuscleID,
                        isZoomed: $isDiagramZoomed
                    )
                    .frame(height: diagramHeight)
                    .padding(.horizontal, 8)
                    .allowsHitTesting(!isLoading)
                    .accessibilityHidden(isLoading)
                }
                .accessibilityLabel(isLoading ? "Estimating muscle activation" : "Muscle activation map")
                .task(id: "\(isLoading)|\(revealToken)|\(reduceMotion)") {
                    revealStartedAt = nil
                    if isLoading {
                        previousColors = muscleColors
                        selectedMuscleID = nil
                        return
                    }
                    let shouldReveal = (!hasAppeared && revealsOnAppear)
                        || displayedRevealToken != revealToken
                    hasAppeared = true
                    displayedRevealToken = revealToken
                    guard shouldReveal, !reduceMotion else {
                        previousColors = nil
                        return
                    }
                    revealStartedAt = Date()
                    do {
                        try await Task.sleep(for: .seconds(MuscleReveal.duration))
                        revealStartedAt = nil
                        previousColors = nil
                    } catch {
                        // A replacement task owns loading and reveal state.
                    }
                }

                if showsActivationSummary {
                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(activations) { activation in
                            activationRow(activation)
                        }
                    }
                    .padding(.vertical, 14)
                }
            }
            .frame(height: showsActivationSummary ? nil : cardHeight)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityElement(children: .contain)
        }
    }

    private func activationRow(_ activation: ExerciseActivation) -> some View {
        let percent = min(max(activation.activationPercent, 0), 100)
        let color = activationColor(for: percent)

        return VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(activation.muscleName)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)

                Spacer(minLength: 12)

                Text("\(Int(percent.rounded()))%")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .tracking(-0.25)
                    .foregroundStyle(.black)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AppTheme.secondarySurface.opacity(0.78))

                    Capsule()
                        .fill(color)
                        .frame(width: proxy.size.width * percent / 100)
                }
            }
            .frame(height: 7)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            Color(uiColor: .systemGray6).opacity(0.62),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(activation.muscleName), \(Int(percent.rounded())) percent activation"
        )
    }

    private func activationColor(for percent: Double) -> Color {
        MuscleActivationPalette.color(for: percent, activityHex: higherActivityHex)
    }

    private func activationMapColor(for percent: Double) -> Color {
        MuscleActivationPalette.interpolatedColor(for: percent, activityHex: higherActivityHex)
    }

    private func mapIDs(for name: String, gender: BodyMapGender) -> [Int] {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ids: [Int]
        if ["chest", "pectorals", "pecs", "pec"].contains(normalized) {
            ids = [1, 2]
        } else {
            ids = MuscleMapResolver.resolveIDs(for: name)
        }

        // The female anatomy has one chest region (ID 1), unlike the male
        // anatomy's separate upper and lower chest regions (IDs 1 and 2).
        if gender == .female && ids.contains(where: { $0 == 1 || $0 == 2 }) {
            return [1]
        }

        return ids
    }
}

struct ExerciseLeaderboardCard: View {
    let performers: [ExerciseTopPerformer]
    let authToken: String?

    var body: some View {
        VStack(spacing: 0) {
            if performers.isEmpty {
                Text("No recorded performance data yet.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 26)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(performers.enumerated()), id: \.element.id) { index, performer in
                        NavigationLink {
                            CommunityProfileView(userID: performer.userId, authToken: authToken)
                        } label: {
                            ExerciseLeaderboardRow(
                                performer: performer,
                                fallbackRank: index + 1
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct ExerciseLeaderboardRow: View {
    let performer: ExerciseTopPerformer
    let fallbackRank: Int

    private var rank: Int {
        performer.rank ?? fallbackRank
    }

    private var initials: String {
        let text = performer.userName
            .split(whereSeparator: \.isWhitespace)
            .prefix(2)
            .compactMap(\.first)
            .map(String.init)
            .joined()
            .uppercased()
        return text.isEmpty ? "M" : text
    }

    private var performedDate: Date {
        let timestamp = performer.performedAt < 1_000_000_000_000
            ? performer.performedAt
            : performer.performedAt / 1_000
        return Date(timeIntervalSince1970: timestamp)
    }

    private var rankTint: Color {
        switch rank {
        case 1: .orange
        case 2: .blue
        case 3: .purple
        default: AppTheme.accent
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? .white : AppTheme.secondaryText)
                .frame(width: 32, height: 32)
                .background {
                    Circle()
                        .fill(
                            rank <= 3
                                ? AnyShapeStyle(rankTint.gradient)
                                : AnyShapeStyle(AppTheme.secondarySurface)
                        )
                }

            UserAvatarView(
                imageURLString: performer.userImageUrl,
                initials: initials,
                size: 42,
                showsShadow: false,
                showsBorder: false
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(performer.userName)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)

                    if performer.isSelf == true {
                        Text("You")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(AppTheme.accentBackground, in: Capsule())
                    }
                }

            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                performanceView

                Text(performedDate.formatted(date: .abbreviated, time: .omitted))
                    .font(.system(size: 13.7, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            Color(uiColor: .systemGray6).opacity(0.62),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Rank \(rank), \(performer.userName), \(performer.label)"
        )
    }

    @ViewBuilder
    private var performanceView: some View {
        if let strengthPerformance {
            Text("\(Text(strengthPerformance.reps).foregroundStyle(AppTheme.primaryText))\(Text("@").foregroundStyle(AppTheme.primaryText.opacity(0.52)))\(Text(strengthPerformance.weight).foregroundStyle(AppTheme.primaryText))\(Text("lb").foregroundStyle(AppTheme.primaryText.opacity(0.52)))")
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .tracking(-0.25)
            .lineLimit(1)
        } else {
            Text(performer.label)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .tracking(-0.25)
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
        }
    }

    private var strengthPerformance: (reps: String, weight: String)? {
        if performer.kind == "strength",
           let reps = performer.reps,
           let weightLb = performer.weightLb {
            return (compactNumber(reps), compactNumber(weightLb))
        }

        let legacyParts = performer.label.components(separatedBy: " lb x ")
        guard legacyParts.count == 2,
              !legacyParts[0].isEmpty,
              !legacyParts[1].isEmpty else {
            return nil
        }

        return (reps: legacyParts[1], weight: legacyParts[0])
    }

    private func compactNumber(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}
