import SwiftUI

struct CommunityActivitySection: View {
    let activity: [CommunityActivity]
    let ranks: [String: Int]
    let authToken: String?

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
            HStack {
                Text("Community Activity")
                    .font(.headline)
                Spacer()
                NavigationLink {
                    LeaderboardView(authToken: authToken)
                } label: {
                    Text("Leaderboard")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .modifier(LiquidGlassPillButtonStyle())
                }
                .buttonStyle(.plain)
            }

            if activity.isEmpty {
                Text("Recent workouts from the community will appear here.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: AppTheme.Spacing.compact) {
                        ForEach(activity) { item in
                            NavigationLink {
                                CommunityProfileView(userID: item.userId, authToken: authToken)
                            } label: {
                                CommunityActivityCard(item: item, rank: ranks[item.userId])
                            }
                            .buttonStyle(AppStoreButtonStyle())
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, AppTheme.Spacing.screen, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .padding(.horizontal, -AppTheme.Spacing.screen)
            }
        }
    }
}

private struct CommunityActivityCard: View {
    let item: CommunityActivity
    let rank: Int?
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                ZStack(alignment: .topTrailing) {
                    UserAvatarView(
                        imageURLString: item.userImageUrl,
                        initials: initials,
                        size: 44,
                        showsShadow: false
                    )

                    if let rank {
                        Text("#\(rank)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(communityRankTint(higherActivityHex, shade: 1), in: Capsule())
                            .offset(x: 6, y: -6)
                    }
                }
                Spacer()
                Text(item.startDate, format: .relative(presentation: .named))
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            Text(item.userName)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
            HStack(spacing: 6) {
                Text("\(item.exercisesCount) exercises")
                Circle()
                    .fill(AppTheme.secondaryText.opacity(0.55))
                    .frame(width: 3, height: 3)
                    .accessibilityHidden(true)
                let streak = item.streak ?? 1
                Image(systemName: "flame.fill")
                    .foregroundStyle(.orange)
                Text("\(streak) days")
            }
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
        }
        .padding(12)
        .frame(width: 154, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
        .contentShape(RoundedRectangle(cornerRadius: 18))
    }

    private var initials: String {
        item.userName.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }
}

struct LeaderboardView: View {
    enum Filter: String, CaseIterable { case all = "All"; case following = "Following" }

    let authToken: String?
    @State private var entries: [LeaderboardEntry] = []
    @State private var filter: Filter = .all
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var displayedEntries: [LeaderboardEntry] {
        filter == .all ? entries : entries.filter { $0.isFollowing || $0.isFriend }
    }

    var body: some View {
        ZStack {
            AppTheme.dashboardBackground.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Most active in the last 2 months (sessions + sets)")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                    Picker("Leaderboard filter", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if isLoading {
                        ProgressView().frame(maxWidth: .infinity).padding(40)
                    } else if let errorMessage {
                        ContentUnavailableView("Couldn’t load leaderboard", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
                    } else if displayedEntries.isEmpty {
                        ContentUnavailableView(filter == .following ? "No followed users yet" : "No recent activity", systemImage: "trophy")
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(displayedEntries) { LeaderboardRow(entry: $0, authToken: authToken) }
                        }
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22))
                    }
                }
                .padding(20)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
        }
        .navigationTitle("Leaderboard")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard let authToken else { isLoading = false; errorMessage = "Sign in again to view the leaderboard."; return }
        do {
            entries = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).query(
                path: "home:leaderboard", args: ConvexEmptyArgs(), authToken: authToken, as: [LeaderboardEntry].self
            )
        } catch { errorMessage = error.localizedDescription }
        isLoading = false
    }
}

private struct LeaderboardRow: View {
    let entry: LeaderboardEntry
    let authToken: String?
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @State private var isFollowing: Bool
    @State private var isUpdating = false

    init(entry: LeaderboardEntry, authToken: String?) {
        self.entry = entry
        self.authToken = authToken
        _isFollowing = State(initialValue: entry.isFollowing)
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(entry.rank.map { "#\($0)" } ?? "–")
                .font(.caption.weight(entry.rank.map { $0 <= 3 } == true ? .bold : .medium))
                .foregroundStyle(entry.rank.map { $0 <= 3 } == true
                    ? communityRankTint(higherActivityHex, shade: 0.82)
                    : AppTheme.secondaryText)
                .frame(width: 34)
            NavigationLink {
                CommunityProfileView(userID: entry.userId, authToken: authToken)
            } label: {
                HStack(spacing: 12) {
                    UserAvatarView(imageURLString: entry.userImageUrl, initials: initials, size: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.userName).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text("\(entry.setsCount) sets / \(entry.sessionsCount) sessions")
                            .font(.caption).foregroundStyle(AppTheme.secondaryText)
                        if let streak = entry.streak, streak > 0 {
                            HStack(spacing: 4) {
                                Image(systemName: "flame.fill")
                                    .foregroundStyle(.orange)
                                Text("\(streak) days")
                            }
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(AppTheme.secondaryText)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(streak) day workout streak")
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            if entry.isSelf { Text("You").font(.caption.weight(.semibold)).foregroundStyle(AppTheme.accent) }
            else {
                Button(isUpdating ? "…" : (isFollowing ? "Following" : (entry.isFollowedBy ? "Follow Back" : "Follow"))) {
                    Task { await toggleFollow() }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(isFollowing ? AppTheme.primaryText : .white)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .modifier(CommunityFollowButtonStyle(isFollowing: isFollowing))
                .buttonStyle(.plain)
                .disabled(isUpdating)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    private var initials: String {
        entry.userName.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }

    private func toggleFollow() async {
        guard let authToken else { return }
        isUpdating = true; defer { isUpdating = false }
        let path = isFollowing ? "users:unfollowUser" : "users:followUser"
        if let response = try? await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).mutation(path: path, args: ConvexUserIDArgs(userId: entry.userId), authToken: authToken, as: FollowResponse.self) {
            isFollowing = response.isFollowing
        }
    }
}

struct CommunityProfileView: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let userID: String
    let authToken: String?
    @State private var profile: CommunityUserProfile?
    @State private var isLoading = true
    @State private var isUpdating = false
    @State private var isUpdatingBlock = false
    @State private var errorMessage: String?
    @State private var showingBlockConfirmation = false
    @State private var leaderboardRank: Int?
    @State private var showsCompactTitle = false
    @State private var selectedWeekStart = Calendar.current.startOfWeek(containing: Date())
    @State private var selectedCalendarSession: RecentSession?

    var body: some View {
        ScrollView {
            if isLoading {
                CommunityProfileSkeleton()
                    .transition(.opacity)
            } else if let profile {
                let layout = verticalSizeClass == .compact
                    ? AnyLayout(ProfileColumnsLayout())
                    : AnyLayout(VStackLayout(spacing: 14))
                layout {
                    if let leaderboardRank {
                        NavigationLink {
                            LeaderboardView(authToken: authToken)
                        } label: {
                            CommunityProfileAvatar(
                                imageURLString: profile.imageUrl,
                                initials: initials(profile.name),
                                rank: leaderboardRank
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ranked #\(leaderboardRank). Show full leaderboard")
                    } else {
                        CommunityProfileAvatar(
                            imageURLString: profile.imageUrl,
                            initials: initials(profile.name)
                        )
                    }
                    Text(profile.name)
                        .font(.largeTitle.bold())
                        .background {
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: CommunityProfileTitleMaxYPreferenceKey.self,
                                    value: proxy.frame(in: .named("communityProfileScroll")).maxY
                                )
                            }
                        }
                    if let email = profile.email { Text(email).foregroundStyle(.secondary) }
                    if !profile.isSelf && !profile.isBlocked {
                        Button(isUpdating ? "Updating…" : (profile.isFollowing ? "Following" : (profile.isFollowedBy ? "Follow Back" : "Follow"))) { Task { await toggleFollow() } }
                            .font(.body.weight(.semibold))
                            .foregroundStyle(profile.isFollowing ? AppTheme.primaryText : .white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .modifier(
                                CommunityFollowButtonStyle(
                                    isFollowing: profile.isFollowing
                                )
                            )
                            .buttonStyle(.plain)
                            .disabled(isUpdating)
                    }
                    if profile.isBlocked {
                        ContentUnavailableView(
                            "Blocked",
                            systemImage: "person.crop.circle.badge.xmark",
                            description: Text("You will not see each other in community activity.")
                        )
                        .padding(.top, 12)
                    } else if profile.isPrivate && !profile.isSelf {
                        ContentUnavailableView("Private profile", systemImage: "lock.fill", description: Text("This athlete’s training is private."))
                            .padding(.top, 12)
                    } else {
                        HomeWeekCalendar(
                            summary: profile.weeklySummary,
                            recentSessions: profile.recentSessions,
                            openSession: { selectedCalendarSession = $0 },
                            currentWeekStart: $selectedWeekStart
                        )
                        .frame(maxWidth: .infinity)

                        if !profile.isSelf {
                            let detailsLayout = horizontalSizeClass == .regular
                                ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                                : AnyLayout(VStackLayout(spacing: 14))
                            detailsLayout {
                                CommunityProfileStats(
                                    weeklyMuscleUsage: profile.weeklyMuscleUsage,
                                    recentSessions: profile.recentSessions,
                                    gender: BodyMapGender(profileValue: profile.gender)
                                )
                                recentSessionsView(for: profile)
                            }
                        } else {
                            recentSessionsView(for: profile)
                        }
                    }
                    if !profile.isSelf {
                        Button(role: profile.isBlocked ? nil : .destructive) {
                            if profile.isBlocked {
                                Task { await unblockUser() }
                            } else {
                                showingBlockConfirmation = true
                            }
                        } label: {
                            if isUpdatingBlock {
                                ProgressView()
                            } else {
                                Text(profile.isBlocked ? "Unblock User" : "Block User")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .modifier(DestructiveLiquidGlassButtonStyle())
                        .buttonStyle(.plain)
                        .disabled(isUpdatingBlock)
                        .padding(.top, 8)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
                .transition(.opacity)
            } else { ContentUnavailableView("Profile unavailable", systemImage: "person.slash") }
        }
        .coordinateSpace(name: "communityProfileScroll")
        .onPreferenceChange(CommunityProfileTitleMaxYPreferenceKey.self) { titleMaxY in
            showsCompactTitle = titleMaxY <= 0
        }
        .background(AppTheme.dashboardBackground.ignoresSafeArea())
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(showsCompactTitle ? (profile?.name ?? "") : "")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $selectedCalendarSession) { session in
            NavigationStack {
                CommunitySessionSummaryView(session: session)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { selectedCalendarSession = nil }
                        }
                    }
            }
        }
        .confirmationDialog(
            "Block \(profile?.name ?? "this user")?",
            isPresented: $showingBlockConfirmation,
            titleVisibility: .visible
        ) {
            Button("Block User", role: .destructive) {
                Task { await blockUser() }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("You will not see each other in community activity.")
        }
    }

    private func initials(_ name: String) -> String { name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined() }

    @ViewBuilder
    private func recentSessionsView(for profile: CommunityUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recent Sessions")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
            if profile.recentSessions.isEmpty {
                Text("No sessions recorded yet.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            } else {
                VStack(spacing: 2) {
                    let displayedSessions = Array(profile.recentSessions.prefix(5))
                    ForEach(Array(displayedSessions.enumerated()), id: \.element.id) { index, session in
                        NavigationLink {
                            CommunitySessionSummaryView(session: session)
                        } label: {
                            RecentSessionRow(
                                session: session,
                                isFirst: index == displayedSessions.startIndex,
                                isLast: index == displayedSessions.index(before: displayedSessions.endIndex)
                            )
                        }
                        .buttonStyle(AppStoreButtonStyle())
                        .accessibilityHint("Show workout details")
                    }
                }
            }
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func load() async {
        guard let authToken else { isLoading = false; return }
        let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)
        async let fetchedProfile: CommunityUserProfile? = try? await client.query(
            path: "home:userProfileOverview",
            args: UserProfileArgs(userId: userID, days: 180, recentSessionsLimit: 25, timeZone: TimeZone.current.identifier),
            authToken: authToken,
            as: CommunityUserProfile?.self
        )
        async let leaderboard: [LeaderboardEntry]? = try? await client.query(
            path: "home:leaderboard",
            args: ConvexEmptyArgs(),
            authToken: authToken,
            as: [LeaderboardEntry].self
        )

        profile = await fetchedProfile
        let fetchedLeaderboard = await leaderboard
        leaderboardRank = fetchedLeaderboard?.first(where: { $0.userId == userID })?.rank
        withAnimation(.easeOut(duration: 0.18)) {
            isLoading = false
        }
    }
    private func toggleFollow() async {
        guard let authToken, var current = profile else { return }
        isUpdating = true; defer { isUpdating = false }
        let path = current.isFollowing ? "users:unfollowUser" : "users:followUser"
        if let response = try? await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).mutation(path: path, args: ConvexUserIDArgs(userId: userID), authToken: authToken, as: FollowResponse.self) {
            current.isFollowing = response.isFollowing; profile = current
        }
    }
    private func blockUser() async {
        guard let authToken else { return }
        isUpdatingBlock = true
        defer { isUpdatingBlock = false }
        do {
            _ = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).mutation(
                path: "users:blockUser",
                args: ConvexUserIDArgs(userId: userID),
                authToken: authToken,
                as: BlockResponse.self
            )
            errorMessage = nil
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    private func unblockUser() async {
        guard let authToken else { return }
        isUpdatingBlock = true
        defer { isUpdatingBlock = false }
        do {
            _ = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).mutation(
                path: "users:unblockUser",
                args: ConvexUserIDArgs(userId: userID),
                authToken: authToken,
                as: BlockResponse.self
            )
            errorMessage = nil
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ProfileColumnsLayout: Layout {
    var spacing: CGFloat = 28

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 700
        let columnWidth = max(0, (width - spacing) / 2)
        let left = subviews.prefix(4).reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.init(width: columnWidth, height: nil)).height }
        let right = subviews.dropFirst(4).reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.init(width: columnWidth, height: nil)).height }
        return CGSize(width: width, height: max(left, right))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columnWidth = max(0, (bounds.width - spacing) / 2)
        var y: CGFloat = bounds.minY
        for (index, subview) in subviews.enumerated() {
            let isLeft = index < 4
            let x = isLeft ? bounds.minX : bounds.minX + columnWidth + spacing
            if !isLeft && index == 4 { y = bounds.minY }
            let size = subview.sizeThatFits(.init(width: columnWidth, height: nil))
            subview.place(at: CGPoint(x: x, y: y), proposal: .init(width: columnWidth, height: size.height))
            y += size.height + 14
        }
    }
}

private struct CommunityProfileSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(AppTheme.skeletonFillSubtle)
                    .frame(width: 156, height: 156)
                Circle()
                    .fill(AppTheme.skeletonFill)
                    .frame(width: 132, height: 132)
            }

            skeletonLine(width: 190, height: 36)
            skeletonLine(width: 148, height: 17)
            skeletonLine(width: 96, height: 18)
            Capsule()
                .fill(AppTheme.skeletonFill)
                .frame(width: 112, height: 44)

            VStack(alignment: .leading, spacing: 12) {
                skeletonLine(width: 92, height: 20)

                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(AppTheme.surface)
                    .frame(height: 292)
                    .overlay {
                        VStack(spacing: 14) {
                            Circle()
                                .fill(AppTheme.skeletonFill)
                                .frame(width: 118, height: 172)
                            skeletonLine(width: 150, height: 12)
                        }
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)

            VStack(alignment: .leading, spacing: 12) {
                skeletonLine(width: 142, height: 20)

                VStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(AppTheme.skeletonFillSubtle)
                                .frame(width: 44, height: 44)

                            VStack(alignment: .leading, spacing: 7) {
                                skeletonLine(width: 152, height: 15)
                                skeletonLine(width: 104, height: 12)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(AppTheme.surface)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(.top, 12)
        }
        .padding(20)
        .opacity(reduceMotion ? 1 : (isPulsing ? 0.62 : 1))
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.85).repeatForever(autoreverses: true),
            value: isPulsing
        )
        .onAppear {
            guard !reduceMotion else { return }
            isPulsing = true
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func skeletonLine(width: CGFloat, height: CGFloat) -> some View {
        Capsule()
            .fill(AppTheme.skeletonFill)
            .frame(width: width, height: height)
    }
}

private struct DestructiveLiquidGlassButtonStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(
                .regular.tint(.red.opacity(colorScheme == .dark ? 0.22 : 0.12)).interactive(),
                in: Capsule()
            )
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .fill(.red.opacity(colorScheme == .dark ? 0.18 : 0.08))
                }
                .overlay {
                    Capsule()
                        .stroke(.red.opacity(colorScheme == .dark ? 0.28 : 0.16), lineWidth: 0.8)
                }
        }
    }
}

private struct CommunityProfileTitleMaxYPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = .greatestFiniteMagnitude

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct CommunityFollowButtonStyle: ViewModifier {
    let isFollowing: Bool
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    private var followTint: Color {
        communityRankTint(higherActivityHex, shade: 1)
    }

    func body(content: Content) -> some View {
        if isFollowing {
            content.modifier(TransparentLiquidGlassCapsuleStyle())
        } else if #available(iOS 26, *) {
            content.glassEffect(
                .regular.tint(followTint.opacity(colorScheme == .dark ? 0.44 : 0.78)).interactive(),
                in: Capsule()
            )
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule().fill(followTint.opacity(colorScheme == .dark ? 0.44 : 0.78))
                }
                .overlay {
                    Capsule()
                        .stroke(.white.opacity(colorScheme == .dark ? 0.18 : 0.62), lineWidth: 0.8)
                }
        }
    }
}

private struct CommunityProfileAvatar: View {
    let imageURLString: String?
    let initials: String
    var rank: Int?
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    var body: some View {
        ZStack(alignment: .topTrailing) {
            UserAvatarView(
                imageURLString: imageURLString,
                initials: initials,
                size: 132,
                showsShadow: false
            )
            .padding(8)

            if let rank {
                VStack(spacing: 0) {
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 29, weight: .bold))
                    Text("#\(rank)")
                        .font(.caption.weight(.heavy))
                }
                .foregroundStyle(communityRankTint(higherActivityHex, shade: 0.82))
                .shadow(color: .white, radius: 0, x: -2, y: 0)
                .shadow(color: .white, radius: 0, x: 2, y: 0)
                .shadow(color: .white, radius: 0, x: 0, y: -2)
                .shadow(color: .white, radius: 0, x: 0, y: 2)
                .frame(width: 58, height: 58)
                .offset(x: 8, y: -8)
            }
        }
        .frame(width: 156, height: 156)
        .modifier(CommunityAvatarGlassStyle(colorScheme: colorScheme))
    }
}

private func communityRankTint(_ hex: String, shade: Double) -> Color {
    ActivityColorSettings.isDefaultColor(hex)
        ? AppTheme.accent
        : ActivityColorSettings.bodyMapColor(at: shade, from: hex)
}

private struct CommunityAvatarGlassStyle: ViewModifier {
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(
                .regular.tint(AppTheme.dashboardBackground.opacity(colorScheme == .dark ? 0.72 : 0.56)).interactive(),
                in: Circle()
            )
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle().fill(AppTheme.dashboardBackground.opacity(colorScheme == .dark ? 0.76 : 0.58))
                }
                .overlay {
                    Circle().stroke(.white.opacity(colorScheme == .dark ? 0.14 : 0.38), lineWidth: 0.8)
                }
        }
    }
}

private struct CommunityProfileStats: View {
    let weeklyMuscleUsage: [MuscleUsageSummaryItem]?
    let recentSessions: [RecentSession]
    let gender: BodyMapGender
    @State private var showingLastAvailableWeek = false

    private var currentWeekItems: [MuscleUsageSummaryItem]? {
        let calendar = Calendar.current
        guard let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else {
            return nil
        }

        let sessions = recentSessions.filter {
            calendar.dateInterval(of: .weekOfYear, for: $0.startedAtDate)?.start == currentWeekStart
        }
        return renderableItems(muscleUsageItems(from: sessions))
    }

    private var lastAvailableWeek: (start: Date, items: [MuscleUsageSummaryItem])? {
        let calendar = Calendar.current
        let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start
        let sessionsByWeek = Dictionary(grouping: recentSessions) { session in
            calendar.dateInterval(of: .weekOfYear, for: session.startedAtDate)?.start
        }

        return sessionsByWeek
            .compactMap { weekStart, sessions -> (start: Date, items: [MuscleUsageSummaryItem])? in
                guard let weekStart, weekStart != currentWeekStart else { return nil }
                guard let items = renderableItems(muscleUsageItems(from: sessions)) else { return nil }
                return (weekStart, items)
            }
            .max(by: { $0.start < $1.start })
    }

    private func muscleUsageItems(from sessions: [RecentSession]) -> [MuscleUsageSummaryItem]? {
        var categorySets: [String: Int] = [:]
        for session in sessions {
            let categories = session.topCategoryNames.filter { !$0.isEmpty }
            guard !categories.isEmpty else { continue }
            let setsPerCategory = session.totalSets / categories.count
            let remainder = session.totalSets % categories.count
            for (index, category) in categories.enumerated() {
                categorySets[category, default: 0] += setsPerCategory + (index < remainder ? 1 : 0)
            }
        }

        let items = categorySets.map { name, sets in
            MuscleUsageSummaryItem(id: name, name: name, sets: sets, exercises: [])
        }.sorted { $0.sets > $1.sets }

        return items.isEmpty ? nil : items
    }

    private func renderableItems(_ items: [MuscleUsageSummaryItem]?) -> [MuscleUsageSummaryItem]? {
        guard let items else { return nil }
        let renderable = items.filter {
            $0.sets > 0 && !MuscleMapResolver.resolveIDs(for: $0.name).isEmpty
        }
        return renderable.isEmpty ? nil : renderable
    }

    private var displayedItems: [MuscleUsageSummaryItem]? {
        if showingLastAvailableWeek {
            return lastAvailableWeek?.items
        }

        if let weeklyMuscleUsage = renderableItems(weeklyMuscleUsage) {
            return weeklyMuscleUsage
        }

        return currentWeekItems
    }

    private var displayedPeriod: String {
        guard showingLastAvailableWeek, let start = lastAvailableWeek?.start else { return "This week" }
        return "Week of \(start.formatted(.dateTime.month(.abbreviated).day()))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if displayedItems != nil {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Body Map")
                        .font(.headline)
                    Text(displayedPeriod)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                    Spacer(minLength: 0)
                }
            }

            if let displayedItems {
                MuscleMapCardView(
                    items: displayedItems,
                    periodLabel: displayedPeriod,
                    gender: gender,
                    weekStart: showingLastAvailableWeek ? lastAvailableWeek?.start : nil,
                    onShowCurrentWeek: showingLastAvailableWeek ? {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showingLastAvailableWeek = false
                        }
                    } : nil
                )
            } else {
                VStack(spacing: 12) {
                    ContentUnavailableView(
                        "Body map unavailable",
                        systemImage: "figure.strengthtraining.traditional",
                        description: Text("This user's activity for the week is not available.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)

                    if let lastAvailableWeek {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) {
                                showingLastAvailableWeek = true
                            }
                        } label: {
                            Label(
                                "Show week of \(lastAvailableWeek.start.formatted(.dateTime.month(.abbreviated).day()))",
                                systemImage: "calendar"
                            )
                        }
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .modifier(LiquidGlassPillButtonStyle())
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 20)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
        .padding(.top, 12)
    }
}

private struct CommunitySessionSummaryView: View {
    let session: RecentSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(session.startedAtDate.formatted(date: .complete, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                    Text("\(session.totalSets) sets")
                        .font(.title3.weight(.bold))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Exercises")
                        .font(.headline)

                    ForEach(session.exercises) { exercise in
                        HStack {
                            Text(exercise.exerciseName)
                                .font(.body.weight(.semibold))
                            Spacer()
                            Text("\(exercise.setCount) sets")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .padding(16)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }
            .padding(20)
        }
        .background(AppTheme.dashboardBackground.ignoresSafeArea())
        .navigationTitle(session.titleText)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct BlockedUsersView: View {
    let authToken: String?
    @State private var blockedUsers: [BlockedUser] = []
    @State private var isLoading = true
    @State private var unblockingUserID: String?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            AppTheme.dashboardBackground.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isLoading {
                        ProgressView().frame(maxWidth: .infinity).padding(40)
                    } else if let errorMessage {
                        ContentUnavailableView("Couldn’t load blocked people", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
                    } else if blockedUsers.isEmpty {
                        ContentUnavailableView("No blocked people", systemImage: "person.crop.circle.badge.checkmark", description: Text("People you block will appear here."))
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(blockedUsers) { user in
                                BlockedUserRow(
                                    user: user,
                                    authToken: authToken,
                                    isUnblocking: unblockingUserID == user.userId,
                                    unblock: { await unblock(user) }
                                )
                                if user.id != blockedUsers.last?.id {
                                    Divider().padding(.leading, 70)
                                }
                            }
                        }
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22))
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Blocked People")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard let authToken else {
            isLoading = false
            errorMessage = "Sign in again to view blocked people."
            return
        }

        do {
            blockedUsers = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).query(
                path: "users:listBlockedUsers",
                args: ConvexEmptyArgs(),
                authToken: authToken,
                as: [BlockedUser].self
            )
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func unblock(_ user: BlockedUser) async {
        guard let authToken else { return }
        unblockingUserID = user.userId
        defer { unblockingUserID = nil }
        do {
            _ = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).mutation(
                path: "users:unblockUser",
                args: ConvexUserIDArgs(userId: user.userId),
                authToken: authToken,
                as: BlockResponse.self
            )
            blockedUsers.removeAll { $0.userId == user.userId }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct BlockedUserRow: View {
    let user: BlockedUser
    let authToken: String?
    let isUnblocking: Bool
    let unblock: () async -> Void

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink {
                CommunityProfileView(userID: user.userId, authToken: authToken)
            } label: {
                HStack(spacing: 12) {
                    UserAvatarView(imageURLString: user.imageUrl, initials: initials, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(user.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text("Blocked \(user.blockedAtDate, format: .dateTime.month(.abbreviated).day().year())")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button {
                Task { await unblock() }
            } label: {
                if isUnblocking {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Unblock")
                }
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
            .disabled(isUnblocking)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var initials: String {
        user.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }
}
