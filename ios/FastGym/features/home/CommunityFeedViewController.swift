import SwiftUI
import UIKit

enum WorkoutReaction: String, CaseIterable, Codable {
    case like, strong, fire

    var label: String {
        switch self {
        case .like: AppLanguage.text("Like")
        case .strong: AppLanguage.text("Strong")
        case .fire: AppLanguage.text("Fire")
        }
    }

    var symbol: String {
        switch self {
        case .like: "heart"
        case .strong: "dumbbell"
        case .fire: "flame"
        }
    }

    var color: Color {
        switch self {
        case .like: Color(red: 1.00, green: 0.22, blue: 0.40)
        case .strong: Color(red: 0.22, green: 0.48, blue: 1.00)
        case .fire: Color(red: 1.00, green: 0.48, blue: 0.10)
        }
    }
}

struct CommunityFeedReaction: Decodable {
    var counts: [String: Int]
    var myReaction: WorkoutReaction?
}

struct CommunityFeedPage: Decodable {
    var page: [CommunityFeedPost]
    var isDone: Bool
    var continueCursor: String
}

struct CommunityFeedPost: Decodable, Identifiable {
    struct Record: Decodable {
        var exerciseName: String
        var weightLb: Double
        var reps: Int
        var kind: String
    }

    var id: String
    var userId: String
    var userName: String
    var userImageUrl: URL?
    var title: String?
    var startedAt: Double
    var durationMinutes: Int?
    var setsCount: Int
    var exercisesCount: Int
    var exerciseNames: [String]
    var records: [Record]
    var recentRecords: Bool
    var counts: [String: Int]
    var myReaction: WorkoutReaction?
    var canReact: Bool

    /// Moves the viewer's reaction and keeps the counts in step.
    mutating func apply(_ reaction: WorkoutReaction?) {
        guard reaction != myReaction else { return }
        if let myReaction { counts[myReaction.rawValue] = max(0, counts[myReaction.rawValue, default: 0] - 1) }
        if let reaction { counts[reaction.rawValue, default: 0] += 1 }
        myReaction = reaction
    }
}

final class CommunityFeedViewController: UIHostingController<CommunityFeedView> {
    init(store: GymStore, openProfile: @escaping (CommunityFeedPost) -> Void, openLeaderboard: @escaping () -> Void) {
        super.init(rootView: CommunityFeedView(store: store, openProfile: openProfile, openMember: { _ in }, openLeaderboard: openLeaderboard))
        rootView = CommunityFeedView(store: store, openProfile: openProfile, openMember: { [weak self] member in
            let profile = CommunityProfileViewController(store: store, userId: member.userId, name: member.userName, imageUrl: member.userImageUrl)
            self?.navigationController?.pushViewController(profile, animated: true)
        }, openLeaderboard: openLeaderboard)
        title = AppLanguage.text("Community feed")
        navigationItem.largeTitleDisplayMode = .never
    }

    @MainActor required dynamic init?(coder: NSCoder) { nil }
}

/// The top three members over everyone's recent workouts. On a wide screen
/// (the open iPhone Duo) the top three stand in their own column.
struct CommunityFeedView: View {
    let store: GymStore
    let openProfile: (CommunityFeedPost) -> Void
    let openMember: (CommunityEntry) -> Void
    let openLeaderboard: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var posts: [CommunityFeedPost] = []
    @State private var leaders: [CommunityEntry]?
    @State private var podiumPlayed = false
    @State private var cursor: String?
    @State private var finished = false
    @State private var loading = false
    @State private var loadFailed = false
    /// Posts that have already come into view, so scrolling back doesn't replay the entrance.
    @State private var revealed: Set<String> = []
    @State private var revealOrder: [String: Int] = [:]
    /// The reaction last tapped on each post, until the server has it.
    @State private var wanted: [String: WorkoutReaction?] = [:]
    @State private var saving: Set<String> = []
    @State private var failedReaction: String?

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 620 && !typeSize.isAccessibilitySize
            HStack(alignment: .top, spacing: 0) {
                if wide {
                    ScrollView { leaderboard.padding(.leading, 20).padding(.vertical, 12) }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                        .frame(width: min(max(geometry.size.width * 0.38, 260), 340))
                }
                // One scroll view for both layouts, so folding keeps its place.
                ScrollView {
                    VStack(spacing: 0) {
                        if !wide { leaderboard.padding(.bottom, 12) }
                        feed
                    }
                    .frame(maxWidth: 600)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { await refresh() }
            }
        }
        .background(Color(uiColor: Theme.pageBackground).ignoresSafeArea())
        .tint(Color(uiColor: Theme.accent))
        .task { if posts.isEmpty { await refresh() } }
    }

    // MARK: Leaderboard

    private var leaderboard: some View {
        VStack(spacing: 8) {
            HStack {
                Text(AppLanguage.text("Top members"))
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: openLeaderboard) {
                    HStack(spacing: 4) {
                        Text(AppLanguage.text("View all"))
                        Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .feedGlass()
            }
            // Space is held while loading so the posts don't jump. The
            // pedestals melt into the page instead of sitting in a card.
            if leaders == nil || topThree.count == 3 {
                FeedPodium(members: topThree, played: $podiumPlayed) { id in
                    if let member = topThree.first(where: { $0.userId == id }) { openMember(member) }
                }
                .opacity(topThree.count == 3 ? 1 : 0)
                .accessibilityHidden(topThree.count < 3)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            }
        }
    }

    private var topThree: [CommunityEntry] {
        guard let leaders, leaders.count >= 3 else { return [] }
        return Array(leaders.prefix(3))
    }

    // MARK: Posts

    private var feed: some View {
        LazyVStack(spacing: 0) {
            ForEach(posts) { post in
                VStack(spacing: 0) {
                    if post.id != posts.first?.id { Divider() }
                    CommunityPostView(
                        post: post,
                        shown: revealed.contains(post.id),
                        revealIndex: revealOrder[post.id, default: 0],
                        failed: failedReaction == post.id,
                        openProfile: { openProfile(post) },
                        react: { react($0, to: post.id) }
                    )
                    .padding(.vertical, 20)
                }
                .onAppear { revealed.insert(post.id) }
            }
            if loading {
                ProgressView().padding(24)
            } else if loadFailed {
                VStack(spacing: 10) {
                    Text(AppLanguage.text("Couldn’t load community workouts.")).foregroundStyle(.secondary)
                    Button(AppLanguage.text("Retry")) { Task { await load() } }.buttonStyle(.bordered)
                }
                .padding(24)
            } else if finished && posts.isEmpty {
                ContentUnavailableView(AppLanguage.text("No community workouts yet"), systemImage: "person.2")
            } else if !finished && cursor != nil {
                Button { Task { await load() } } label: {
                    Text(AppLanguage.text("Load more workouts"))
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 20)
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .feedGlass()
                .padding(.vertical, 16)
            }
        }
    }

    // MARK: Loading

    private func refresh() async {
        async let board: Void = loadLeaders()
        await load(reset: true)
        await board
    }

    private func loadLeaders() async {
        do {
            leaders = try await store.featureQuery("home:leaderboard")
        } catch {
            // Keep a podium already on screen; otherwise leave just the button.
            if !Task.isCancelled && leaders == nil { leaders = [] }
        }
    }

    private func load(reset: Bool = false) async {
        guard !loading else { return }
        if reset { cursor = nil }
        let requestedCursor = cursor
        loading = true
        loadFailed = false
        defer { loading = false }
        do {
            let options: [String: Any] = ["numItems": 6, "cursor": requestedCursor.map { $0 as Any } ?? NSNull()]
            let result: CommunityFeedPage = try await store.featureQuery("communityFeed:list", args: ["paginationOpts": options])
            try Task.checkCancellation()
            // A tap still being saved is newer than what the server sent.
            let page = result.page.map { fresh in
                var post = fresh
                if let reaction = wanted[post.id] { post.apply(reaction) }
                return post
            }
            if requestedCursor == nil { posts = [] }
            add(page)
            cursor = result.continueCursor
            finished = result.isDone
        } catch {
            if !Task.isCancelled { loadFailed = true }
        }
    }

    private func add(_ page: [CommunityFeedPost]) {
        let known = Set(posts.map(\.id))
        let fresh = page.filter { !known.contains($0.id) }
        for (index, post) in fresh.enumerated() { revealOrder[post.id] = index }
        posts.append(contentsOf: fresh)
    }

    // MARK: Reactions

    /// Shows the reaction right away and saves it behind the scenes. Taps made
    /// while one is saving are sent after it, so the last tap always wins.
    private func react(_ reaction: WorkoutReaction, to id: String) {
        guard let index = posts.firstIndex(where: { $0.id == id }) else { return }
        failedReaction = nil
        let before = CommunityFeedReaction(counts: posts[index].counts, myReaction: posts[index].myReaction)
        let next = posts[index].myReaction == reaction ? nil : reaction
        posts[index].apply(next)
        wanted.updateValue(next, forKey: id)
        guard saving.insert(id).inserted else { return }
        Task { await save(id, undo: before) }
    }

    private func save(_ id: String, undo before: CommunityFeedReaction) async {
        defer { saving.remove(id) }
        // What the server last confirmed, for undoing a failed tap.
        var confirmed = before
        while let sending = wanted[id] {
            do {
                var args: [String: Any] = ["sessionId": id]
                if let sending { args["reaction"] = sending.rawValue }
                let updated: CommunityFeedReaction = try await store.featureMutation("communityFeed:setReaction", args: args)
                confirmed = updated
                guard let latest = wanted[id], latest == sending else { continue }
                wanted.removeValue(forKey: id)
                settle(id, updated)
            } catch {
                // If another tap arrived while this request was in flight, keep
                // trying the newer choice instead of rolling it back with the
                // failed older request.
                if let latest = wanted[id], latest != sending { continue }
                wanted.removeValue(forKey: id)
                failedReaction = id
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                settle(id, confirmed)
            }
        }
    }

    private func settle(_ id: String, _ state: CommunityFeedReaction) {
        guard let index = posts.firstIndex(where: { $0.id == id }) else { return }
        posts[index].counts = state.counts
        posts[index].myReaction = state.myReaction
    }
}

// MARK: - Post

private struct CommunityPostView: View {
    let post: CommunityFeedPost
    let shown: Bool
    let revealIndex: Int
    let failed: Bool
    let openProfile: () -> Void
    let react: (WorkoutReaction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Group {
                author
                VStack(alignment: .leading, spacing: 4) {
                    Text(post.title ?? AppLanguage.text("Workout"))
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if !post.exerciseNames.isEmpty {
                        Text(post.exerciseNames.map { AppLanguage.displayName($0, category: "exercise") }.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                stats
                if !post.records.isEmpty { records }
            }
            .modifier(FeedReveal(shown: shown, index: revealIndex, blurs: true))
            if post.canReact || post.counts.values.contains(where: { $0 > 0 }) {
                // Full labels when they fit, otherwise just icons and counts.
                ViewThatFits(in: .horizontal) {
                    reactionRow(labels: true)
                    reactionRow(labels: false)
                }
                // Blur would flatten the glass, so the buttons only rise and fade.
                .modifier(FeedReveal(shown: shown, index: revealIndex + 1, blurs: false))
            }
            if failed {
                Text(AppLanguage.text("Couldn’t update your reaction. Try again."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var author: some View {
        Button(action: openProfile) {
            HStack(spacing: 12) {
                FeedAvatar(name: post.userName, url: post.userImageUrl)
                VStack(alignment: .leading, spacing: 1) {
                    Text(post.userName).font(.subheadline.bold())
                    Text(time).font(.caption).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var time: String {
        let date = Date(timeIntervalSince1970: post.startedAt / 1000)
        if Date.now.timeIntervalSince(date) < 6 * 86_400 {
            return date.formatted(.relative(presentation: .named).locale(AppLanguage.locale))
        }
        return date.formatted(.dateTime.day().month().hour().minute().locale(AppLanguage.locale))
    }

    private var stats: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 26) { statItems }
            VStack(alignment: .leading, spacing: 6) { statItems }
        }
    }

    @ViewBuilder private var statItems: some View {
        stat(post.exercisesCount, AppLanguage.countUnit(post.exercisesCount, english: ("exercise", "exercises"), ukrainian: ("вправа", "вправи", "вправ")))
        stat(post.setsCount, AppLanguage.countUnit(post.setsCount, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів")))
        if let duration = post.durationMinutes { stat(duration, AppLanguage.text("min")) }
    }

    private func stat(_ value: Int, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(value)").font(.system(.title3, design: .rounded).bold()).monospacedDigit()
            Text(unit).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var records: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(AppLanguage.text(post.recentRecords ? "Recent bests" : "Personal records"))
            } icon: {
                Image(systemName: "trophy.fill").foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.10))
            }
            .font(.subheadline.bold())
            ForEach(Array(post.records.enumerated()), id: \.offset) { _, record in
                let name = AppLanguage.displayName(record.exerciseName, category: "exercise")
                let kind = AppLanguage.text(record.kind == "weight" ? "Weight" : "Reps")
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.subheadline)
                        Text(kind).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text("\(WeightUnit.text(record.weightLb)) × \(record.reps)")
                        .font(.system(.body, design: .rounded).bold())
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func reactionRow(labels: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(WorkoutReaction.allCases, id: \.self) { reaction in
                let count = post.counts[reaction.rawValue, default: 0]
                if post.canReact {
                    ReactionButton(reaction: reaction, count: count, selected: post.myReaction == reaction, showsLabel: labels) {
                        react(reaction)
                    }
                } else if count > 0 {
                    Label("\(count)", systemImage: reaction.symbol + ".fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(reaction.color)
                        .padding(.trailing, 8)
                        .accessibilityLabel("\(reaction.label) \(count)")
                }
            }
        }
    }
}

// MARK: - Reactions

/// A glass pill. Tapping it fills it with the reaction's color, pops the icon,
/// rolls the count, sends a ring and a burst of icons up, and taps the phone.
private struct ReactionButton: View {
    let reaction: WorkoutReaction
    let count: Int
    let selected: Bool
    let showsLabel: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bursts = 0

    var body: some View {
        Button {
            if selected {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } else {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                bursts += 1
            }
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0.3)) { action() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: selected ? reaction.symbol + ".fill" : reaction.symbol)
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(selected ? .white : reaction.color)
                    .modifier(ReactionPop(trigger: reduceMotion ? 0 : bursts, tilts: reaction == .strong))
                if showsLabel { Text(reaction.label).lineLimit(1).fixedSize() }
                if count > 0 {
                    Text("\(count)")
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(count)))
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(selected ? .white : .primary)
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .feedGlass(tint: selected ? reaction.color : nil)
        .overlay(alignment: .leading) {
            if !reduceMotion {
                ReactionBurst(trigger: bursts, reaction: reaction)
                    .offset(x: 23)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        // The burst flies over the neighbouring pills.
        .zIndex(selected ? 1 : 0)
        .accessibilityLabel(count > 0 ? "\(reaction.label) \(count)" : reaction.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ReactionPop: ViewModifier {
    let trigger: Int
    let tilts: Bool

    private struct Pose {
        var scale = 1.0
        var angle = 0.0
    }

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Pose(), trigger: trigger) { view, pose in
            view.scaleEffect(pose.scale).rotationEffect(.degrees(pose.angle))
        } keyframes: { _ in
            KeyframeTrack(\.scale) {
                CubicKeyframe(0.7, duration: 0.08)
                SpringKeyframe(1.5, duration: 0.18, spring: .snappy)
                SpringKeyframe(1, duration: 0.45, spring: .bouncy)
            }
            KeyframeTrack(\.angle) {
                CubicKeyframe(tilts ? -24 : -10, duration: 0.14)
                CubicKeyframe(tilts ? 18 : 8, duration: 0.14)
                SpringKeyframe(0, duration: 0.4, spring: .bouncy)
            }
        }
    }
}

/// A ring that opens and fades, with small copies of the icon drifting up.
private struct ReactionBurst: View {
    let trigger: Int
    let reaction: WorkoutReaction

    private struct Piece {
        var x: CGFloat, rise: CGFloat, size: CGFloat, spin: Double, start: CGFloat
    }

    private static let pieces: [Piece] = [
        Piece(x: -22, rise: 62, size: 13, spin: -30, start: 0),
        Piece(x: 6, rise: 96, size: 20, spin: 12, start: 0.04),
        Piece(x: 34, rise: 74, size: 15, spin: 34, start: 0.02),
        Piece(x: -8, rise: 118, size: 12, spin: -18, start: 0.14),
        Piece(x: 52, rise: 48, size: 11, spin: 46, start: 0.08),
        Piece(x: 24, rise: 126, size: 14, spin: 22, start: 0.18),
        Piece(x: -34, rise: 36, size: 10, spin: -44, start: 0.06),
    ]

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .keyframeAnimator(initialValue: CGFloat(1), trigger: trigger) { view, progress in
                view.overlay {
                    if progress < 1 {
                        ZStack {
                            ring(progress)
                            ForEach(Array(Self.pieces.enumerated()), id: \.offset) { _, piece in
                                icon(piece, progress)
                            }
                        }
                        .fixedSize()
                    }
                }
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(1, duration: 0.95)
            }
    }

    private func ring(_ progress: CGFloat) -> some View {
        let t = min(1, progress / 0.45)
        let eased = 1 - pow(1 - t, 3)
        return Circle()
            .stroke(reaction.color, lineWidth: 4 * (1 - eased))
            .frame(width: 16 + 46 * eased, height: 16 + 46 * eased)
            .opacity(1 - t)
    }

    private func icon(_ piece: Piece, _ progress: CGFloat) -> some View {
        let t = max(0, (progress - piece.start) / (1 - piece.start))
        let eased = 1 - pow(1 - t, 3)
        let fade = t < 0.5 ? 1 : 1 - (t - 0.5) / 0.5
        return Image(systemName: reaction.symbol + ".fill")
            .font(.system(size: piece.size, weight: .bold))
            .foregroundStyle(reaction.color)
            .scaleEffect(min(1, 0.3 + eased * 1.2))
            .rotationEffect(.degrees(piece.spin * eased))
            .offset(x: piece.x * eased, y: -piece.rise * eased)
            .opacity(t > 0 ? fade : 0)
    }
}

// MARK: - Pieces

private struct FeedAvatar: View {
    let name: String
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Circle().fill(.quaternary)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(ProfileAvatar.initials(name)).font(.subheadline.bold()).foregroundStyle(.secondary)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: url) {
            image = url.flatMap(ProfileAvatar.cached)
            guard image == nil, let url else { return }
            ProfileAvatar.load(url) { loaded in
                if let loaded, url == self.url { image = loaded }
            }
        }
    }
}

/// The podium from the Community list, drawn straight on the page.
private struct FeedPodium: UIViewRepresentable {
    let members: [CommunityEntry]
    @Binding var played: Bool
    let onSelect: (String) -> Void

    func makeUIView(context: Context) -> CommunityPodiumView { CommunityPodiumView() }

    func updateUIView(_ view: CommunityPodiumView, context: Context) {
        view.onSelect = onSelect
        view.configure(members.map { member in
            PodiumPlace(
                userId: member.userId, name: member.userName, imageUrl: member.userImageUrl,
                detail: "\(member.sessionsCount) \(AppLanguage.countUnit(member.sessionsCount, english: ("session", "sessions"), ukrainian: ("тренування", "тренування", "тренувань")))",
                isSelf: member.isSelf == true
            )
        })
        guard members.count == 3, !played else { return }
        // Off the update pass, and after the podium has its size.
        DispatchQueue.main.async {
            guard !played else { return }
            played = true
            view.layoutIfNeeded()
            view.playEntrance()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: CommunityPodiumView, context: Context) -> CGSize? {
        let width = min(proposal.width ?? 360, 460)
        let height = uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        return CGSize(width: width, height: height)
    }
}

/// `BlurReveal`'s entrance for SwiftUI: rises and comes into focus, staggered.
private struct FeedReveal: ViewModifier {
    let shown: Bool
    let index: Int
    let blurs: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let hidden = !shown
        content
            .blur(radius: hidden && blurs && !reduceMotion ? BlurReveal.radius : 0)
            .offset(y: hidden && !reduceMotion ? BlurReveal.rise : 0)
            .opacity(hidden ? 0 : 1)
            .animation(.easeOut(duration: BlurReveal.duration).delay(Double(min(index, 6)) * BlurReveal.interval), value: shown)
    }
}

private extension View {
    /// Liquid Glass on iOS 26, a thin material before it.
    @ViewBuilder func feedGlass(tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(), in: .capsule)
        } else if let tint {
            background(tint, in: Capsule())
        } else {
            background(.thinMaterial, in: Capsule())
        }
    }
}
