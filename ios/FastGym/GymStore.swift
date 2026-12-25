import Foundation
import Network
import Security
import UIKit

@MainActor
final class GymStore {
    static let shared = GymStore()

    enum Phase: Equatable {
        case starting
        case ready
        case failed(String)
    }

    private(set) var phase: Phase = .starting {
        didSet {
            if case .failed = phase { return }
            failureNeedsSignIn = false
        }
    }
    /// The current `.failed` phase can only be fixed by signing in again.
    private(set) var failureNeedsSignIn = false
    private(set) var session: WorkoutSession? {
        didSet {
            if oldValue?.id != session?.id {
                NotificationCenter.default.post(name: Self.breakDidChange, object: self)
            }
        }
    }
    private(set) var catalog: [CatalogExercise] = []
    /// Muscle id → name, so exercises created offline can name their muscles.
    private var muscleNames: [String: String] = [:]
    /// Completed workouts opened on this device; see `loadPastWorkout`.
    private var pastWorkouts: [String: WorkoutSession] = [:]
    /// Muscle-level suggestions for the live workout; see `refreshCoachSuggestions`.
    private(set) var coachSuggestions: CoachSuggestions?
    /// What to do next, for Home's "Start with" row and the workout's "Next" row; see `refreshNextExercises`.
    private(set) var nextExercises: NextExercises?
    private var nextExercisesKey: String?
    private var nextExercisesQuery: ConvexLiveSync.QueryId?
    private var coachKey: String?
    /// Bumped whenever `catalog` or `recent` change, so screens can skip re-ranking.
    private(set) var catalogVersion = 0
    private(set) var recent: [String: Int] = [:]
    /// Last time each recent exercise was performed, in milliseconds since 1970.
    private(set) var lastUsed: [String: Double] = [:]
    private(set) var catalogReady = false
    /// This week's per-category set goals, from completed workouts.
    private(set) var weeklyTargets: [WeeklyTarget] = []
    /// This week's per-muscle sets, from completed workouts.
    private(set) var weekMuscleUsage: [MuscleUsage] = []
    /// Exercises in other people's live workouts (SGym's "Others are doing").
    private(set) var othersDoing: [OthersExercise] = []
    /// Exercises that hit a personal record in this workout, for the summary.
    private(set) var personalRecordNames: [String] = []
    var featureNotice: String?
    private var shownIconJobs: Set<String> = []
    private(set) var plannedSuggestions: [String: [SuggestedSet]] = [:]
    var isActive: Bool { active }
    var deployment: URL { client.deployment }
    var accountCacheKey: String? { (tokens?.token ?? client.token).flatMap(Self.cacheKey).map { Account.scoped($0, deployment: deployment) } }
    var legacyAccountCacheKey: String? {
        (tokens?.token ?? client.token).flatMap { token in
            (Self.jwtClaims(token)?["sub"] as? String).map { Account.scoped("user:\($0)", deployment: deployment) }
        }
    }
    var healthSyncNamespace: String { "\(deployment.host ?? "convex"):\(workoutJournalAccountKey ?? "signed-out")" }
    /// Convex JWT subjects are userID|authSessionID. A new login must recover
    /// that user's outbox while never exposing it to a different user.
    var convexUserId: String? {
        (tokens?.token ?? client.token).flatMap { token in
            (Self.jwtClaims(token)?["sub"] as? String)?.split(separator: "|").first.map(String.init)
        }
    }
    var workoutJournalAccountKey: String? {
        convexUserId.map { Account.scoped("user:\($0)", deployment: deployment) }
    }

    func notePersonalRecord(_ exerciseName: String) {
        if !personalRecordNames.contains(exerciseName) { personalRecordNames.append(exerciseName) }
    }

    /// Called when a background write fails after the screen already moved on.
    var onWriteError: ((Error) -> Void)?

    // MARK: Break timer

    /// Rest lengths offered when long-pressing the break button.
    static let breakDurationChoices: [TimeInterval] = [60, 90, 120, 150, 180, 240, 300]
    private static let breakDurationKey = "FastGym.breakDuration"

    /// Rest between sets; SGym's 3 minutes unless another length was picked.
    static var breakDuration: TimeInterval {
        get {
            let saved = UserDefaults.standard.double(forKey: breakDurationKey)
            return saved > 0 ? saved : 3 * 60
        }
        set {
            UserDefaults.standard.set(newValue, forKey: breakDurationKey)
        }
    }

    /// Short label for a break length: "3 min", "1½ min".
    static func breakDurationText(_ duration: TimeInterval) -> String {
        let halfMinutes = Int((duration / 30).rounded())
        return halfMinutes % 2 == 0 ? "\(halfMinutes / 2) min" : "\(halfMinutes / 2)½ min"
    }
    /// Posted when the break starts, stops or restarts. Separate from `observe`
    /// so a timer tap doesn't re-render every screen.
    static let breakDidChange = Notification.Name("GymStore.breakDidChange")
    private static let breakKey = "FastGym.workoutBreak"
    private struct SavedBreak: Codable {
        let account: String
        let sessionID: String
        let end: Date
    }
    private let breakDefaults: UserDefaults
    private var savedBreak: SavedBreak?
    private var restExpiryTask: Task<Void, Never>?

    /// When the running break ends; past dates mean the break is over time.
    /// Restore only after the owning account and workout have loaded. Local
    /// workout IDs keep their timer when the outbox assigns their server ID.
    var breakEnd: Date? {
        guard let savedBreak, let session,
              savedBreak.account == workoutJournalAccountKey,
              (localToServer[savedBreak.sessionID] ?? savedBreak.sessionID) == (localToServer[session.id] ?? session.id)
        else { return nil }
        return savedBreak.end
    }

    func setBreakEnd(_ date: Date?) {
        let previous = breakEnd
        restExpiryTask?.cancel()
        restExpiryTask = nil
        if let date {
            guard active, let session, let account = workoutJournalAccountKey else { return }
            let timer = SavedBreak(account: account, sessionID: localToServer[session.id] ?? session.id, end: date)
            guard let data = try? JSONEncoder().encode(timer) else { return }
            savedBreak = timer
            breakDefaults.set(data, forKey: Self.breakKey)
        } else {
            savedBreak = nil
            breakDefaults.removeObject(forKey: Self.breakKey)
        }
        guard previous != breakEnd else { return }
        NotificationCenter.default.post(name: Self.breakDidChange, object: self)
        if let date, startsServices {
            let remaining = date.timeIntervalSinceNow
            if remaining > 0 {
                let durationSeconds = max(1, Int(remaining.rounded()))
                Analytics.track(.restTimerStarted, properties: [
                    "duration_seconds": durationSeconds,
                    "expires_at_ms": Int64((date.timeIntervalSince1970 * 1000).rounded()),
                ])
                restExpiryTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                    guard !Task.isCancelled, let self, self.active, self.breakEnd == date else { return }
                    Analytics.track(.restTimerExpired, properties: ["duration_seconds": durationSeconds])
                }
            }
        }
    }

    /// Restarts the break from now, like SGym after a set is logged.
    func startBreak() {
        setBreakEnd(Date().addingTimeInterval(Self.breakDuration))
    }

    /// Saves a new break length and starts a break of that length.
    func startBreak(duration: TimeInterval) {
        Self.breakDuration = duration
        setBreakEnd(Date().addingTimeInterval(duration))
    }

    func toggleBreak() {
        setBreakEnd(breakEnd == nil ? Date().addingTimeInterval(Self.breakDuration) : nil)
    }

    private let client: ConvexClient

    /// Offline UI fixtures can restore their own journal without starting the
    /// account, cache, network monitor or live subscription services.
    init(client: ConvexClient = ConvexClient(), journalDirectory: URL? = nil, startsServices: Bool = true, breakDefaults: UserDefaults = .standard) {
        self.client = client
        self.breakDefaults = breakDefaults
        savedBreak = breakDefaults.data(forKey: Self.breakKey).flatMap { try? JSONDecoder().decode(SavedBreak.self, from: $0) }
        // The old deadline has no account/workout owner and cannot be safely restored.
        breakDefaults.removeObject(forKey: "FastGym.breakEndDate")
        self.startsServices = startsServices
        live = ConvexLiveSync(deployment: client.deployment)
        workoutJournal = WorkoutJournal(directory: journalDirectory)
    }
    private let workoutJournal: WorkoutJournal
    private let startsServices: Bool
    private var pendingWorkoutWrites: [WorkoutJournal.Write] = []
    private var workoutSyncTask: Task<Void, Never>?
    private var workoutRetryTask: Task<Void, Never>?
    private var retryDelay: Double = 2
    /// Consecutive syncs that failed for a reason other than being offline.
    private var syncFailures = 0
    private var journalRestoreFailed = false
    private(set) var workoutSyncError: String?
    var pendingWorkoutWriteCount: Int { pendingWorkoutWrites.count }
    /// Only states worth a line on screen: offline or a failed sync. Routine
    /// saves stay silent, since the line pushes the workout down while shown.
    var workoutSyncStatus: String? {
        if let workoutSyncError { return "Changes saved on this device. \(workoutSyncError)" }
        if isOffline {
            return pendingWorkoutWrites.isEmpty ? "Offline · Changes save on this device" : "Saved on this device · Syncs when online"
        }
        return nil
    }
    /// Pushes session changes as they happen; polling only covers gaps while it reconnects.
    private let live: ConvexLiveSync
    private var liveSessionQuery: ConvexLiveSync.QueryId?
    private var liveSessionId: String?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var tokens: AuthTokens?
    private var observers: [UUID: () -> Void] = [:]
    private var notificationScheduled = false

    // MARK: Workout together

    struct PartnerLink {
        var sessionId: String
        var me: WorkoutPartner?
        /// Everyone else still training in the shared workout, in join order.
        var partners: [PartnerWorkoutState.Partner]
        /// Room for one more person (four at most).
        var canInvite: Bool
        var partnerIds: [String] { partners.map(\.person.userId) }
    }
    private var partnerLink: PartnerLink?

    /// A friend you could link with right now, for the grid menu.
    struct QuickLinkFriend: Decodable, Equatable {
        var userId: String
        var name: String
        var imageUrl: String?
        /// "live" (in a workout) or "online" (app open recently).
        var status: String
        /// Workout start, or the last time the app was open, in ms.
        var since: Double
        var isLive: Bool { status == "live" }
        var person: WorkoutPartner { WorkoutPartner(userId: userId, name: name, imageUrl: imageUrl) }
    }
    private(set) var quickLinks: [QuickLinkFriend] = []
    private(set) var quickLinksFetchedAt: Date?
    private var lastPresencePing: Date?

    /// Friends who are training or have the app open.
    func refreshQuickLinks() async {
        #if DEBUG
        // Sample friends for checking the grid menu without a second account.
        if ProcessInfo.processInfo.arguments.contains("-FastGymQuickLinkDemo") {
            let now = Date().timeIntervalSince1970 * 1000
            quickLinks = [
                QuickLinkFriend(userId: "demo-live", name: "Sasha Demo", imageUrl: nil, status: "live", since: now - 23 * 60_000),
                QuickLinkFriend(userId: "demo-online", name: "Max Demo", imageUrl: nil, status: "online", since: now),
            ]
            quickLinksFetchedAt = Date()
            return
        }
        #endif
        quickLinks = []
        quickLinksFetchedAt = nil
        guard session != nil, client.token != nil else { return }
        let minute = (Date().timeIntervalSince1970 / 60).rounded(.down)
        guard let rows: [QuickLinkFriend] = try? await request({
            try await self.client.query("sessionInvites:quickLinks", args: ["minute": minute])
        }) else { return }
        quickLinks = rows
        quickLinksFetchedAt = Date()
        for url in rows.compactMap({ $0.imageUrl.flatMap(URL.init(string:)) }) where ProfileAvatar.cached(url) == nil {
            ProfileAvatar.load(url) { _ in }
        }
    }

    /// Lets mutual follows see you're online. At most every two minutes while
    /// the app is in front; the server skips writes closer than a minute.
    private func pingPresenceIfDue() async {
        guard active, phase == .ready, client.token != nil, !isOffline else { return }
        if let last = lastPresencePing, Date().timeIntervalSince(last) < 120 { return }
        lastPresencePing = Date()
        let _: Ack? = try? await request { try await self.client.mutation("sessionInvites:ping", args: [:]) }
        await AppVersionReport.reportIfDue(account: accountCacheKey) { args in
            let _: Ack = try await self.request { try await self.client.mutation("appVersions:report", args: args) }
        }
    }

    /// Forgets the cached link so the next check asks the server again.
    func invalidatePartnerLink() {
        partnerCheckedAt = nil
    }
    private var partnerCheckedAt: Date?
    private var partnerCheck: Task<PartnerLink?, Never>?

    /// The last known link for the current workout, without a query, so
    /// exercise pages can lay out the switch before they appear.
    var cachedPartnerLink: PartnerLink? {
        guard let link = partnerLink, link.sessionId == session?.id else { return nil }
        return link
    }

    /// The partners of a linked workout, for the exercise page's You / partner
    /// switch. Checked when a page appears, at most every 15 seconds, so
    /// unlinked workouts cost one small query per page view at most.
    func checkPartnerLink() async -> PartnerLink? {
        guard let sessionId = session?.id else { return nil }
        // A workout still only on this device can't have partners yet, and the
        // server rejects its local id. Skip, without caching the answer, so the
        // check runs once the workout has a server id.
        guard let serverSessionId = serverID(for: sessionId) else { return nil }
        if let at = partnerCheckedAt, Date().timeIntervalSince(at) < 15, partnerLink.map({ $0.sessionId == sessionId }) ?? true {
            return partnerLink
        }
        if let partnerCheck { return await partnerCheck.value }
        let task = Task<PartnerLink?, Never> {
            guard let state: PartnerWorkoutState = try? await self.featureQuery("sessionInvites:state", args: ["sessionId": serverSessionId]) else { return self.partnerLink }
            guard let invitation = state.invitation, invitation.status == "accepted" else { return nil }
            let active = state.allPartners.filter(\.isActive)
            guard !active.isEmpty else { return nil }
            return PartnerLink(sessionId: sessionId, me: state.me, partners: active, canInvite: state.roomForMore)
        }
        partnerCheck = task
        let link = await task.value
        partnerCheck = nil
        partnerLink = link
        partnerCheckedAt = Date()
        return link
    }
    private var writeGeneration: UInt64 = 0
    private let networkMonitor = NWPathMonitor()
    private(set) var isOffline = false
    private var hasNetworkStatus = false
    private var reconnectTask: Task<Void, Never>?
    private var writes = 0
    private var writeTail: Task<Void, Never>?
    /// Local ids handed to the screen before the server assigned real ones.
    /// Screens keep using the local id for as long as the app runs.
    private var localToServer: [String: String] = [:]
    private var serverToLocal: [String: String] = [:]
    private var historyCache: [String: [HistorySession]] = [:]
    private var overviewCache: [String: ExerciseOverview] = [:]
    private static let exerciseCacheLimit = 50
    private var exerciseCacheAccess: [String: Date] = [:]
    /// Exercises done this recently get their history fetched ahead of time,
    /// so their chart opens from the device cache instead of the network.
    private static let recentHistoryWindow: TimeInterval = 14 * 24 * 60 * 60
    private var historyPrefetch: Task<Void, Never>?
    /// `lastUsed` value each exercise's history was last prefetched for.
    private var historyPrefetchedThrough: [String: Double] = [:]
    private var polling: Task<Void, Never>?
    private var refreshTask: Task<AuthTokens, Error>?
    private var cacheSave: Task<Void, Never>?
    private var started = false
    private var active = true
    private(set) var usingDefaultAccount = false
    // Pending edits are already durable and stay scoped to this user on sign-out.
    // Allow reauthentication when a refresh token expires; never strand a draft.
    var canSwitchAccount: Bool { writes == 0 && workoutSyncTask == nil && !journalRestoreFailed }

    func observe(_ body: @escaping () -> Void) -> UUID {
        let id = UUID()
        observers[id] = body
        return id
    }

    func stopObserving(_ id: UUID) {
        observers[id] = nil
    }

    func bootstrap() {
        guard startsServices, !started else { return }
        started = true
        TrainingWidgetBridge.start()
        // Parse the body map off the main thread before the overview card needs it.
        Task.detached(priority: .utility) {
            _ = MuscleMapSVGRegistry.heads.count
            _ = MuscleMapSVGRegistry.musclePaths.count
        }
        restoreFromDisk()
        networkMonitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor [weak self] in self?.networkChanged(available: available) }
        }
        networkMonitor.start(queue: DispatchQueue(label: "space.sgym.fastgym.network"))
        Task { await self.signInAndLoad() }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self else { return }
                guard !Task.isCancelled, UIApplication.shared.applicationState != .background else { continue }
                await self.pingPresenceIfDue()
                await self.renewTokenAheadOfExpiry()
                guard !self.live.isConnected else { continue }
                await self.refreshSession()
            }
        }
        live.subscribe("exerciseIcons:list") { [weak self] update in
            guard let self, case .value(let data) = update,
                  let jobs = try? JSONDecoder().decode([ExerciseIconJob].self, from: data) else { return }
            let completed = jobs.filter { ["succeeded", "failed", "superseded"].contains($0.status) && !self.shownIconJobs.contains($0.id) }
            guard !completed.isEmpty else { return }
            for job in completed { self.shownIconJobs.insert(job.id) }
            self.featureNotice = completed.map { job in
                job.status == "succeeded" ? "New icon ready for \(job.name)." : "Icon for \(job.name): \(job.error ?? "The exercise changed before generation finished.")"
            }.joined(separator: "\n")
            Task {
                await self.reloadCatalog()
                for job in completed {
                    let _: Ack? = try? await self.featureMutation("exerciseIcons:acknowledge", args: ["jobId": job.id])
                }
            }
        }
        live.onAuthError = { [weak self] in
            Task { await self?.renewToken() }
        }
        live.subscribe("home:unfinishedSession") { [weak self] update in
            self?.receiveUnfinished(update)
        }
        let center = NotificationCenter.default
        lifecycleObservers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.live.stop() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.active, self.phase == .ready else { return }
                    self.live.start()
                    Task {
                        if self.workoutSyncError != nil { self.resetSyncFailure() }
                        await self.refreshSession()
                        await self.loadOthersDoing()
                        self.notify()
                    }
                }
            },
        ]
    }

    func deactivate() {
        active = false
        historyPrefetch?.cancel()
        networkMonitor.cancel()
        reconnectTask?.cancel()
        polling?.cancel()
        polling = nil
        cacheSave?.cancel()
        cacheSave = nil
        workoutSyncTask?.cancel()
        workoutRetryTask?.cancel()
        live.stop()
        lifecycleObservers.forEach(NotificationCenter.default.removeObserver)
        lifecycleObservers = []
    }

    /// Posted, with a `message` for the login screen, after the store signed itself out.
    static let sessionEndedNotification = Notification.Name("FastGym.sessionEnded")
    static let sessionExpiredMessage = "Your session expired. Please sign in again."

    /// Signs out to the login screen when the server refused to renew the session:
    /// only signing in again can fix that. Other renewal failures may be temporary
    /// and keep the session for a retry. Unsynced edits stay in the journal.
    @discardableResult
    private func signOutIfRefused(_ error: Error) -> Bool {
        guard Self.isDefinitiveRefusal(error) else { return false }
        guard active else { return true }
        clearSession()
        NotificationCenter.default.post(name: Self.sessionEndedNotification, object: self, userInfo: ["message": Self.sessionExpiredMessage])
        return true
    }

    /// The server answered that the session can't be renewed: only signing in again helps.
    private static func isDefinitiveRefusal(_ error: Error) -> Bool {
        error is AuthExpired || (error as? ConvexError)?.isRejected == true
    }

    /// Ends the session from a failed Home screen and shows the sign-in screen.
    /// Unsynced workout changes stay in the journal for the same account.
    func signInAgain() {
        signOutIfRefused(AuthExpired(message: Self.sessionExpiredMessage))
    }

    /// Forgets the session on this device. Returns its token, to end it on the server.
    @discardableResult
    private func clearSession() -> String? {
        let token = tokens?.token
        BodyMapPreference.deactivate()
        TrainingWidgetBridge.clear()
        deactivate()
        WorkoutLiveActivity.shared.stop()
        WorkoutReminders.shared.clear()
        setBreakEnd(nil)
        Analytics.reset()
        TokenKeychain.clear()
        DiskCache.clear()
        return token
    }

    func signOut() async {
        guard canSwitchAccount else { return }
        let token = clearSession()
        if let token {
            let client = ConvexClient(deployment: deployment)
            client.token = token
            let _: Ack? = try? await client.action("auth:signOut")
        }
    }

    static func authenticate(email: String, password: String) async throws -> AuthTokens {
        let client = ConvexClient()
        let response: SignInResponse
        do {
            response = try await client.action(
                "auth:signIn", args: ["provider": "password", "params": [
                    "flow": "signIn", "email": email, "password": password,
                ]]
            )
        } catch is AuthExpired {
            throw ConvexError(message: "Sign in failed. Check your email and password.")
        }
        guard let tokens = response.tokens else {
            throw ConvexError(message: "Sign in did not return a session.")
        }
        return tokens
    }

    func installSession(_ tokens: AuthTokens, isDefault: Bool) throws {
        TrainingWidgetBridge.clear()
        BodyMapPreference.deactivate()
        try TokenKeychain.save(tokens, isDefault: isDefault)
        self.tokens = tokens
        Analytics.identify(userId: convexUserId)
        BodyMapPreference.activate(account: workoutJournalAccountKey)
        usingDefaultAccount = isDefault
        client.token = tokens.token
        live.token = tokens.token
        DiskCache.clear()
        try restoreWorkoutJournal()
    }

    func networkChanged(available: Bool) {
        guard active else { return }
        let wasOffline = hasNetworkStatus && isOffline
        hasNetworkStatus = true
        isOffline = !available
        notify()
        guard available, wasOffline else { return }
        // Back online: a halted sync and a renewal backoff both start over.
        resetSyncFailure()
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            guard let self else { return }
            if self.started { await self.signInAndLoad() }
            else { await self.syncPendingWorkout() }
        }
    }

    func retry() {
        Task { await reconnect() }
    }

    /// Clears a halted sync and a failed load, and tries both again now.
    func reconnect() async {
        resetSyncFailure()
        await syncPendingWorkout()
        await signInAndLoad()
    }

    /// Tries the unsynced workout changes again now, ignoring earlier failures.
    func retrySync() async {
        resetSyncFailure()
        await syncPendingWorkout()
    }

    private func resetSyncFailure() {
        workoutRetryTask?.cancel()
        workoutSyncError = nil
        syncFailures = 0
        retryDelay = 2
    }

    func reloadCatalog() async {
        await loadLists()
        notify()
        scheduleCacheSave()
    }

    func refreshSession() async {
        await renewTokenAheadOfExpiry()
        guard !isOffline, writes == 0, phase == .ready else { return }
        await syncPendingWorkout()
        await reloadSession()
    }

    private func requireConnection() throws {
        if hasNetworkStatus && isOffline {
            throw ConvexError(message: "You're offline. Reconnect to save workout changes.", isNetwork: true)
        }
    }

    func startSession() async throws {
        guard session == nil else { return }
        guard pendingWorkoutWrites.isEmpty else {
            throw ConvexError(message: "Your last workout is saved on this device but hasn’t finished syncing. Let it sync, or retry or discard it, before starting another.")
        }
        let id = Self.localId()
        let now = (Date().timeIntervalSince1970 * 1000).rounded()
        let draft = WorkoutSession(id: id, startedAt: now, exercises: [])
        try saveWorkoutEdit(draft, writes: [.init("home:createSession", ["startedAt": now], localID: id, resultKey: "_id")])
        Analytics.track(.workoutStarted, properties: ["source": "manual"])
        setBreakEnd(nil)
        personalRecordNames = []
        plannedSuggestions = [:]
        // The draft is already saved on the device, so the workout can open
        // now; the server copy is created in the background.
        Task { await syncPendingWorkout() }
    }

    func endSession() async throws {
        guard let session else { return }
        if session.exercises.isEmpty {
            try requireConnection()
            // Ensure the local draft has a server ID before canceling it. The
            // queued create is acknowledged first, then the active row is deleted.
            await syncPendingWorkout()
            guard pendingWorkoutWrites.isEmpty, let current = self.session else {
                throw ConvexError(message: "The empty workout is still syncing. Retry canceling when it finishes.")
            }
            let _: Ack = try await featureMutation("sessions:cancelEmptySession", args: ["sessionId": current.id])
            setBreakEnd(nil)
            personalRecordNames = []
            plannedSuggestions = [:]
            await reloadSession()
            return
        }
        let now = (Date().timeIntervalSince1970 * 1000).rounded()
        // This existing transactional endpoint preserves the captured end time
        // and acknowledges retries after completion without duplicating work.
        try saveWorkoutEdit(nil, writes: [.init("sessions:commitWorkoutSnapshot", [
            "sessionId": session.id, "endedAt": now, "complete": true,
            "pruneMissingExercises": false, "removedSessionExerciseIds": [], "exercises": [],
        ])])
        let loggedExercises = session.exercises.filter { !$0.loggedSets.isEmpty }
        let setCount = loggedExercises.reduce(0) { $0 + $1.loggedSets.count }
        Analytics.track(.workoutFinished, properties: [
            "exercise_count": loggedExercises.count,
            "set_count": setCount,
            "duration_seconds": max(0, Int(((now - session.startedAt) / 1000).rounded())),
        ])
        setBreakEnd(nil)
        personalRecordNames = []
        plannedSuggestions = [:]
        await syncPendingWorkout()
        if !isOffline { await loadWeekly() }
    }

    func updateStartTime(_ date: Date) async throws {
        guard var session else { return }
        let milliseconds = (date.timeIntervalSince1970 * 1000).rounded()
        guard milliseconds > 0, milliseconds <= Date().timeIntervalSince1970 * 1000 else {
            throw ConvexError(message: "Choose a start time before now.")
        }
        session.startedAt = milliseconds
        try saveWorkoutEdit(session, writes: [.init("sessions:updateActiveSessionStartTime", ["sessionId": session.id, "startedAt": milliseconds])])
        await syncPendingWorkout()
    }

    @discardableResult
    func addExercise(_ exerciseId: String) throws -> String {
        guard var session else { throw ConvexError(message: "Start a session first.") }
        if let existing = session.sessionExerciseId(for: exerciseId) { return existing }
        guard let entry = catalog.first(where: { $0.id == exerciseId }) else { throw ConvexError(message: "Load the exercise library before adding this exercise.") }
        let (id, write) = try appendExercise(entry, to: &session)
        try saveWorkoutEdit(session, writes: [write])
        Task { await syncPendingWorkout() }
        return id
    }

    private func appendExercise(_ entry: CatalogExercise, to session: inout WorkoutSession) throws -> (String, WorkoutJournal.Write) {
        let id = Self.localId()
        session.exercises.append(SessionExercise(id: id, exerciseId: entry.id, name: entry.name, exerciseType: entry.exerciseType,
            order: (session.exercises.map(\.order).max() ?? 0) + 1, sets: []))
        let write = try WorkoutJournal.Write("sessions:addExerciseToSession", ["sessionId": session.id, "exerciseId": entry.id], localID: id, resultKey: "sessionExerciseId")
        return (id, write)
    }

    /// Logs a set. With `plannedExerciseId`, the set also takes that
    /// exercise's next planned target, in the same local edit, so the screen
    /// never shows the target it just used while the save is on its way.
    func log(sessionExerciseId: String, kind: String, reps: Double, load: Double, weightLb: Double = 0,
             consumingPlannedSuggestionOf plannedExerciseId: String? = nil) async throws {
        guard var session, let index = session.exercises.firstIndex(where: { $0.id == sessionExerciseId }) else {
            throw ConvexError(message: "That exercise is no longer in the session.")
        }
        let planned = plannedExerciseId.flatMap(plannedSuggestions(consuming:))
        if let draft = session.exercises[index].sets.last(where: { !$0.isLogged }) {
            try await updateSet(draft.id, sessionExerciseId: sessionExerciseId, kind: kind, reps: reps, load: load, weightLb: weightLb, plannedSuggestions: planned)
            Analytics.track(.setLogged, properties: ["kind": kind])
            return
        }
        let metrics = metricArgs(kind: kind, reps: reps, load: load, weightLb: weightLb)
        let id = Self.localId()
        let order = (session.exercises[index].sets.map(\.order).max() ?? 0) + 1
        session.exercises[index].sets.append(SessionSet(id: id, order: order, metrics: SetMetrics(args: metrics)))
        try saveWorkoutEdit(session, writes: [
            .init("sessions:insertEmptySet", ["sessionExerciseId": sessionExerciseId, "clientSetId": id], localID: id, resultKey: "setId"),
            .init("sessions:updateSet", ["setId": id, "metrics": metrics, "editedAt": Self.editTime()]),
        ], plannedSuggestions: planned)
        Analytics.track(.setLogged, properties: ["kind": kind])
        await syncPendingWorkout()
    }

    func updateSet(_ setId: String, sessionExerciseId: String, kind: String, reps: Double, load: Double, weightLb: Double = 0,
                   plannedSuggestions planned: [String: [SuggestedSet]]? = nil) async throws {
        guard var session, let index = session.exercises.firstIndex(where: { $0.id == sessionExerciseId }),
              let row = session.exercises[index].sets.firstIndex(where: { $0.id == setId }) else { return }
        let metrics = metricArgs(kind: kind, reps: reps, load: load, weightLb: weightLb)
        let previous = session.exercises[index].sets[row].historySet
        let base = metricArgs(kind: previous.kind, reps: previous.reps, load: previous.weight, weightLb: previous.weightLb ?? 0)
        session.exercises[index].sets[row].metrics = SetMetrics(args: metrics)
        try saveWorkoutEdit(session, writes: [.init("sessions:updateSet", ["setId": setId, "metrics": metrics, "baseMetrics": base, "editedAt": Self.editTime()])], plannedSuggestions: planned)
        await syncPendingWorkout()
    }

    func updateNotes(_ setId: String, sessionExerciseId: String, notes: String) async throws {
        guard var session, let index = session.exercises.firstIndex(where: { $0.id == sessionExerciseId }),
              let row = session.exercises[index].sets.firstIndex(where: { $0.id == setId }) else { return }
        let current = session.exercises[index].sets[row]
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 2000 else { throw ConvexError(message: "Keep set notes under 2,000 characters.") }
        guard trimmed != (current.notes ?? "") else { return }
        session.exercises[index].sets[row].notes = trimmed.isEmpty ? nil : trimmed
        let values = current.historySet
        let metrics = metricArgs(kind: values.kind, reps: values.reps, load: values.weight, weightLb: values.weightLb ?? 0)
        try saveWorkoutEdit(session, writes: [.init("sessions:updateSet", [
            "setId": setId, "metrics": metrics, "baseMetrics": metrics, "notes": trimmed, "baseNotes": current.notes ?? "",
        ])])
        await syncPendingWorkout()
    }

    func duplicateSet(_ setId: String) async throws {
        guard var session, let index = session.exercises.firstIndex(where: { $0.sets.contains { $0.id == setId } }),
              let source = session.exercises[index].sets.first(where: { $0.id == setId }) else { return }
        let id = Self.localId()
        var copy = source
        copy.id = id
        copy.order = (session.exercises[index].sets.map(\.order).max() ?? 0) + 1
        session.exercises[index].sets.append(copy)
        let values = source.historySet
        var args: [String: Any] = ["setId": id, "metrics": metricArgs(kind: values.kind, reps: values.reps, load: values.weight, weightLb: values.weightLb ?? 0), "editedAt": Self.editTime()]
        if let notes = source.notes { args["notes"] = notes }
        try saveWorkoutEdit(session, writes: [
            .init("sessions:insertEmptySet", ["sessionExerciseId": session.exercises[index].id, "clientSetId": id], localID: id, resultKey: "setId"),
            .init("sessions:updateSet", args),
        ])
        Analytics.track(.setLogged, properties: ["kind": values.kind, "source": "duplicate"])
        await syncPendingWorkout()
    }

    func removeSet(_ setId: String) async throws {
        guard var session else { return }
        for index in session.exercises.indices { session.exercises[index].sets.removeAll { $0.id == setId } }
        try saveWorkoutEdit(session, writes: [.init("sessions:removeSet", ["setId": setId])])
        await syncPendingWorkout()
    }

    func reorderSets(sessionExerciseId: String, orderedIDs: [String]) throws {
        guard var session, let index = session.exercises.firstIndex(where: { $0.id == sessionExerciseId }) else {
            throw ConvexError(message: "This exercise is no longer in the workout.")
        }
        let current = session.exercises[index].sets
        let byID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        guard Set(orderedIDs).count == orderedIDs.count, orderedIDs.allSatisfy({ byID[$0] != nil }) else {
            throw ConvexError(message: "The sets changed. Try reordering them again.")
        }
        let moved = Set(orderedIDs)
        var ordered = orderedIDs.compactMap { byID[$0] } + current.filter { !moved.contains($0.id) }
        guard ordered.map(\.id) != current.map(\.id) else { return }
        for index in ordered.indices { ordered[index].order = Double(index + 1) }
        session.exercises[index].sets = ordered
        try saveWorkoutEdit(session, writes: [.init("sessions:reorderSets", [
            "sessionExerciseId": sessionExerciseId, "sets": ordered.map { ["setId": $0.id] },
        ])])
        Task { await syncPendingWorkout() }
    }

    func removeExercise(_ sessionExerciseId: String) async throws {
        guard var session else { return }
        session.exercises.removeAll { $0.id == sessionExerciseId }
        try saveWorkoutEdit(session, writes: [.init("sessions:removeExerciseFromSession", ["sessionExerciseId": sessionExerciseId, "sessionId": session.id])])
        await syncPendingWorkout()
    }

    // MARK: On-demand feature APIs

    /// All feature screens share token renewal and the existing write queue.
    /// Waits for sign-in when needed: a query sent without a token is answered
    /// with the demo account's data, which this account can't then change.
    func featureQuery<T: Decodable>(_ path: String, args: [String: Any] = [:]) async throws -> T {
        // Checked before any request: a local id would only be rejected by the server.
        let args = try serverArgs(args)
        if client.token == nil { try await ensureToken() }
        return try await request { try await self.client.query(path, args: args) }
    }

    /// The server's id for a workout row the screens hold, or nil while it is
    /// a local id the server hasn't assigned yet.
    func serverID(for id: String) -> String? {
        if let mapped = localToServer[id] { return mapped }
        return Self.isLocal(id) ? nil : id
    }

    static let stillSavingMessage = "This workout is still saving to SGym. Try again in a moment."

    private func serverArgs(_ args: [String: Any]) throws -> [String: Any] {
        do { return try LocalIDGuard.resolve(args, links: localToServer) }
        catch is LocalIDGuard.Unresolved { throw ConvexError(message: Self.stillSavingMessage, isPendingSync: true) }
    }

    /// Server actions that call a model (Plan this session). They read the
    /// account's data on the server, so they don't wait for the write queue.
    func featureAction<T: Decodable>(_ path: String, args: [String: Any] = [:], slow: Bool = false) async throws -> T {
        try AISettings.requireEnabled()
        try requireConnection()
        let args = try serverArgs(args)
        if client.token == nil { try await ensureToken() }
        return try await request { try await self.client.action(path, args: args, slow: slow) }
    }

    func featureMutation<T: Decodable>(_ path: String, args: [String: Any]) async throws -> T {
        if path == "exerciseIcons:start" || path == "exerciseIcons:startDraft" { try AISettings.requireEnabled() }
        try requireConnection()
        if client.token == nil { try await ensureToken() }
        await syncPendingWorkout()
        guard pendingWorkoutWrites.isEmpty else { throw ConvexError(message: "Let your saved workout changes sync before continuing.") }
        // After the sync, which is what gives a started workout its server id.
        let args = try serverArgs(args)
        return try await queued { try await self.request { try await self.client.mutation(path, args: args) } }
    }

    /// Coach chat writes (stop, delete). Unlike `featureMutation` they don't
    /// wait for workout changes to sync, and they accept a `null` result.
    func coachMutation(_ path: String, args: [String: Any]) async throws {
        if client.token == nil { try await ensureToken() }
        do {
            let _: Ack = try await request { try await self.client.mutation(path, args: args) }
        } catch let error as ConvexError where error.message == "The server returned an empty result." {
            // These mutations return null, which the client reports as an empty result.
        }
    }

    /// 1000 club pull-to-refresh: push unsynced sets, then have the server
    /// recompute this account's leaderboard row now rather than at the hourly run.
    func refreshThousandClubRanking() async {
        await syncPendingWorkout()
        try? await coachMutation("thousandClub:refreshMine", args: [:])
    }

    func saveMuscleGoals(_ goals: [MuscleGoal]) async throws {
        guard !goals.isEmpty, Set(goals.map(\.categoryId)).count == goals.count,
              goals.allSatisfy({ (0...40).contains($0.targetSets) }) else {
            throw ConvexError(message: "Choose a target between 0 and 40 sets for each muscle group.")
        }
        let _: Ack = try await featureMutation("goals:setMuscleGoals", args: ["goals": goals.map { ["categoryId": $0.categoryId, "targetSets": $0.targetSets] as [String: Any] }])
        await loadWeekly()
        notify()
        scheduleCacheSave()
    }

    func coachToken() async throws -> String {
        try await ensureToken()
        guard let token = tokens?.token else { throw ConvexError(message: "Please sign in again.") }
        return token
    }

    /// Coach can outlive a deployment's cached auth state. Force one renewal
    /// after the server rejects the token, even when its `exp` is still valid.
    func refreshCoachToken() async throws -> String {
        guard let refresh = tokens?.refreshToken else {
            throw ConvexError(message: "Your session expired. Please sign in again.")
        }
        do { try await refreshToken(refresh) }
        catch {
            if signOutIfRefused(error) { throw ConvexError(message: Self.sessionExpiredMessage) }
            throw error
        }
        guard let token = tokens?.token else {
            throw ConvexError(message: "Please sign in again.")
        }
        return token
    }

    func importPlan(_ plan: WorkoutPlan, into expectedSessionID: String? = nil) async throws -> [String] {
        if let expectedSessionID, session?.id != expectedSessionID {
            throw ConvexError(message: "The active workout changed. Ask Coach for a new plan.")
        }
        guard catalogReady else { throw ConvexError(message: "Wait for the exercise library to load, then try again.") }
        let matches = plan.exercises.map { planned -> (WorkoutPlan.Exercise, CatalogExercise?) in
            if let id = planned.exerciseId { return (planned, catalog.first { $0.id == id && !$0.isArchived }) }
            return (planned, PlanExerciseMatcher.resolve(planned.exerciseName, catalog: catalog))
        }
        guard matches.contains(where: { $0.1 != nil }) else {
            throw ConvexError(message: "None of this plan’s exercise names match the library. Edit the plan in Coach first.")
        }
        let starting = session == nil
        var draft: WorkoutSession
        var writes: [WorkoutJournal.Write] = []
        if let session {
            draft = session
        } else {
            guard pendingWorkoutWrites.isEmpty else {
                throw ConvexError(message: "Your last workout is saved on this device but hasn’t finished syncing. Let it sync, or retry or discard it, before starting another.")
            }
            let id = Self.localId()
            let now = (Date().timeIntervalSince1970 * 1000).rounded()
            draft = WorkoutSession(id: id, startedAt: now, exercises: [])
            writes.append(try .init("home:createSession", ["startedAt": now], localID: id, resultKey: "_id"))
        }
        var existing = Set(draft.exercises.map(\.exerciseId))
        for (_, exercise) in matches {
            guard let exercise, existing.insert(exercise.id).inserted else { continue }
            writes.append(try appendExercise(exercise, to: &draft).1)
        }
        var next = starting ? [:] : plannedSuggestions
        let grouped = Dictionary(grouping: matches.compactMap { planned, exercise in
            exercise.map { (planned, $0) }
        }, by: { $0.1.id })
        for (_, entries) in grouped {
            guard let exercise = entries.first?.1 else { continue }
            let logged = draft.exercises.first { $0.exerciseId == exercise.id }?.loggedSets.map {
                SuggestedSet(role: .working, kind: $0.metrics.kind, reps: Int($0.historySet.reps), weight: $0.historySet.weight,
                             weightLb: $0.historySet.weightLb, duration: $0.metrics.kind == "strength" ? nil : $0.historySet.reps)
            } ?? []
            next[exercise.id] = PlanExerciseMatcher.merge(
                logged: logged, existing: next[exercise.id] ?? [],
                incoming: entries.flatMap { $0.0.sets }.map { $0.suggestion(type: exercise.exerciseType) }
            )
        }
        // Publish the complete draft and its targets before syncing any rows.
        try saveWorkoutEdit(draft, writes: writes, plannedSuggestions: next)
        rememberAppliedPlan(plan.id)
        if starting {
            Analytics.track(.workoutStarted, properties: ["source": "plan"])
            setBreakEnd(nil)
            personalRecordNames = []
        }
        scheduleCacheSave()
        Task { await syncPendingWorkout() }
        return matches.filter { $0.1 == nil }.map { $0.0.exerciseName }
    }

    /// Adds a saved plan to the live workout (or starts one with it), then
    /// archives the plan so it leaves Home's planned workouts. The plan stays in
    /// the plan library. Unlike `importPlan` this is for saved plans only, not
    /// Coach cards that may be added piece by piece.
    func useSavedPlan(_ plan: WorkoutPlan) async throws -> [String] {
        let missing = try await importPlan(plan)
        // The exercises are already in the workout; a failed archive only
        // leaves the plan listed and is retried through the journal.
        try? archiveUsedPlan(plan.id)
        NotificationCenter.default.post(name: .workoutPlanArchived, object: self, userInfo: ["id": plan.id])
        return missing
    }

    var hasAppliedPlan: Bool {
        guard let id = session?.id else { return false }
        return AppliedSessionPlans.containsAny(sessionIDs: AppliedSessionPlans.sessionIDs(id, localToServer: localToServer, serverToLocal: serverToLocal))
    }

    func archiveUsedPlan(_ planID: String) throws {
        guard try !pendingWorkoutWrites.contains(where: {
            guard $0.path == "plannedWorkouts:archiveMine" else { return false }
            return try $0.references(any: [planID])
        }) else { return }
        try saveWorkoutEdit(session, writes: [.init("plannedWorkouts:archiveMine", ["plannedWorkoutId": planID])])
        Task { await syncPendingWorkout() }
    }

    func undoSuggestedPlan(_ planID: String, addedIDs: [String], previousTargets: [String: [SuggestedSet]], importedTargets: [String: [SuggestedSet]]) throws {
        guard var session, hasAppliedPlan(planID) else { return }
        let added = Set(addedIDs)
        let addedExercises = session.exercises.filter { added.contains($0.id) }
        let removals = try addedExercises.map {
            try WorkoutJournal.Write("sessions:removeExerciseFromSession", ["sessionExerciseId": $0.id, "sessionId": session.id])
        }
        session.exercises.removeAll { added.contains($0.id) }
        var targets = plannedSuggestions
        for (id, imported) in importedTargets where imported != previousTargets[id] && imported == targets[id] {
            targets[id] = previousTargets[id]
        }
        for exercise in addedExercises { targets[exercise.exerciseId] = previousTargets[exercise.exerciseId] }
        try saveWorkoutEdit(session, writes: removals, plannedSuggestions: targets)
        forgetAppliedPlan(planID)
        scheduleCacheSave()
        Task { await syncPendingWorkout() }
    }

    /// Whether this plan was already added to the current workout. The record
    /// survives leaving the screen, relaunch, and the local-to-server id swap.
    /// Undo clears it so the suggestion card can come back.
    func hasAppliedPlan(_ planID: String) -> Bool {
        guard let id = session?.id else { return false }
        return AppliedSessionPlans.contains(planID, sessionIDs: AppliedSessionPlans.sessionIDs(id, localToServer: localToServer, serverToLocal: serverToLocal))
    }

    private func rememberAppliedPlan(_ planID: String) {
        guard let id = session?.id else { return }
        AppliedSessionPlans.remember(planID, sessionIDs: AppliedSessionPlans.sessionIDs(id, localToServer: localToServer, serverToLocal: serverToLocal))
    }

    private func forgetAppliedPlan(_ planID: String) {
        guard let id = session?.id else { return }
        AppliedSessionPlans.forget(planID, sessionIDs: AppliedSessionPlans.sessionIDs(id, localToServer: localToServer, serverToLocal: serverToLocal))
    }

    func consumePlannedSuggestion(_ exerciseId: String) {
        guard let next = plannedSuggestions(consuming: exerciseId) else { return }
        do { try savePlannedSuggestions(next); notify(); scheduleCacheSave() }
        catch { featureNotice = "Couldn’t save planned targets. \(error.localizedDescription)"; notify() }
    }

    /// Checkpoint the local edit and its server resolution together.
    func resolveLiveSetSuggestion(_ suggestionId: String, sessionExerciseId: String,
                                  accepting values: (kind: String, reps: Double, load: Double, weightLb: Double)? = nil) async throws {
        guard var session, let index = session.exercises.firstIndex(where: { $0.id == sessionExerciseId }),
              session.exercises[index].setSuggestions?.contains(where: { $0.suggestionId == suggestionId }) == true else {
            throw ConvexError(message: "This set suggestion is no longer pending.")
        }
        var args: [String: Any] = ["sessionExerciseId": sessionExerciseId, "suggestionId": suggestionId]
        session.exercises[index].setSuggestions?.removeAll { $0.suggestionId == suggestionId }
        var localID: String?
        if let values {
            let id = Self.localId()
            let metrics = metricArgs(kind: values.kind, reps: values.reps, load: values.load, weightLb: values.weightLb)
            let order = (session.exercises[index].sets.map(\.order).max() ?? 0) + 1
            session.exercises[index].sets.append(SessionSet(id: id, order: order, metrics: SetMetrics(args: metrics)))
            args["accept"] = ["clientSetId": id, "metrics": metrics] as [String: Any]
            localID = id
        }
        try saveWorkoutEdit(session, writes: [
            .init("sessions:resolveSetSuggestion", args, localID: localID, resultKey: localID.map { _ in "setId" }),
        ])
        if let values {
            Analytics.track(.setSuggestionAccepted, properties: ["source": "live", "kind": values.kind, "edited": false])
            Analytics.track(.setLogged, properties: ["kind": values.kind, "source": "live_suggestion"])
        }
        await syncPendingWorkout()
    }

    /// The planned targets with this exercise's next one used up, or nil
    /// when it has none left.
    private func plannedSuggestions(consuming exerciseId: String) -> [String: [SuggestedSet]]? {
        guard var remaining = plannedSuggestions[exerciseId], !remaining.isEmpty else { return nil }
        remaining.removeFirst()
        var next = plannedSuggestions
        next[exerciseId] = remaining
        return next
    }

    private func savePlannedSuggestions(_ next: [String: [SuggestedSet]]) throws {
        guard let account = workoutJournalAccountKey, session != nil, !journalRestoreFailed else {
            throw ConvexError(message: "Restore your workout before saving planned targets.")
        }
        try workoutJournal.save(.init(session: session, writes: pendingWorkoutWrites, links: localToServer, catalog: catalog, plannedSuggestions: next), account: account)
        plannedSuggestions = next
    }

    func restartWorkout(_ sessionId: String) async throws {
        guard session == nil else { throw ConvexError(message: "Finish your current workout before repeating another one.") }
        let _: Ack = try await featureMutation("sessions:restartCompletedSession", args: ["sessionId": sessionId])
        Analytics.track(.workoutStarted, properties: ["source": "repeat"])
        await reloadSession()
        notify()
    }

    func reopenWorkout(_ sessionId: String) async throws {
        guard session == nil else { throw ConvexError(message: "Finish your current workout before reopening this one.") }
        do {
            let _: Ack = try await featureMutation("sessions:reopenSession", args: ["sessionId": sessionId])
        } catch let error as ConvexError where error.isNetwork {
            try reopenOffline(sessionId)
            await syncPendingWorkout()
            return
        }
        await reloadSession()
        notify()
    }

    /// Reopens a completed workout from its saved copy; the reopen and later edits sync in order.
    private func reopenOffline(_ sessionId: String) throws {
        guard var workout = pastWorkouts[sessionId] else {
            throw ConvexError(message: "Connect once to open this workout, then you can reopen it offline.", isNetwork: true)
        }
        workout.status = "active"
        workout.endedAt = nil
        try saveWorkoutEdit(workout, writes: [.init("sessions:reopenSession", ["sessionId": sessionId])])
        pastWorkouts[sessionId] = nil
        scheduleCacheSave()
        notify()
    }

    /// Fetches the coach page's suggestions for the live workout. Runs again only when `key` changes;
    /// a failed request is retried on the next change.
    func refreshCoachSuggestions(key: String) async {
        guard active, phase == .ready, coachKey != key else { return }
        coachKey = key
        var args: [String: Any] = [:]
        // A workout that hasn't synced yet has no server id; the server then uses the live one.
        if let session, let id = try? serverId(session.id) { args["sessionId"] = id }
        do {
            coachSuggestions = try await featureQuery("sessionCoach:suggestions", args: args)
        } catch {
            coachKey = nil
        }
        notify()
    }

    /// A completed workout, kept on this device after it loads so it can be viewed and reopened offline.
    /// Fetches next-exercise suggestions: for the live workout's exercises, or with none, for
    /// starting a workout. Runs again only when `key` changes; a failed request is retried on the next change.
    @discardableResult
    func refreshNextExercises(key: String, exerciseIds: [String], hidden: Set<String>, limit: Int) async -> NextExercises? {
        guard active, phase == .ready, nextExercisesKey != key else { return nil }
        nextExercisesKey = key
        if let nextExercisesQuery { live.unsubscribe(nextExercisesQuery) }
        nextExercisesQuery = nil
        var args: [String: Any] = [
            // Exercises created offline have no server id yet and can't be matched there.
            "workoutExerciseIds": exerciseIds.filter { !Self.isLocal($0) },
            "excludeExerciseIds": Array(hidden.filter { !Self.isLocal($0) }.prefix(200)),
            "utcOffsetMinutes": TimeZone.current.secondsFromGMT() / 60,
            "limit": limit,
        ]
        if let last = exerciseIds.last, !Self.isLocal(last) { args["afterExerciseId"] = last }
        // A workout that hasn't synced yet has no server id; its sets then don't count toward the week.
        if let session, let id = try? serverId(session.id) { args["sessionId"] = id }
        do {
            let answer: NextExercises = try await featureQuery("sessionCoach:nextExercise", args: args)
            guard active, nextExercisesKey == key else { return nil }
            nextExercises = answer
            // Live suggestions disappear when the other workout ends, without
            // waiting for the owner to log another set or reopen this screen.
            if args["sessionId"] != nil, startsServices {
                nextExercisesQuery = live.subscribe("sessionCoach:nextExercise", args: args) { [weak self] update in
                    guard let self, self.active, self.nextExercisesKey == key else { return }
                    switch update {
                    case .value(let data):
                        guard let answer = try? JSONDecoder().decode(NextExercises.self, from: data) else { return }
                        self.nextExercises = answer
                    case .failed:
                        self.nextExercises = nil
                    }
                    self.notify()
                }
            }
            notify()
            return answer
        } catch {
            guard active, nextExercisesKey == key else { return nil }
            nextExercisesKey = nil
            notify()
            return nil
        }
    }

    func loadPastWorkout(_ id: String) async throws -> WorkoutSession? {
        do {
            let workout: WorkoutSession? = try await featureQuery("sessions:getByIdWithSets", args: ["sessionId": id])
            if let workout {
                pastWorkouts[id] = workout
                if pastWorkouts.count > 30 {
                    // Keep the 30 most recent workouts.
                    let oldest = pastWorkouts.values.sorted { $0.startedAt > $1.startedAt }.dropFirst(30).map(\.id)
                    for key in oldest { pastWorkouts[key] = nil }
                }
                scheduleCacheSave()
            }
            return workout
        } catch let error as ConvexError where error.isNetwork {
            if let cached = pastWorkouts[id] { return cached }
            throw error
        }
    }

    func updateExercise(_ id: String, name: String, type: String, activations: [String: Int], description: String, icon: String? = nil, preserveIcon: Bool = true) async throws {
        var args: [String: Any] = [
            "exerciseId": id, "name": name, "exerciseType": type, "description": description,
            "preserveIcon": preserveIcon && icon == nil,
            "muscleActivations": activations.map { ["muscleGroupId": $0.key, "activationPercent": $0.value] as [String: Any] },
        ]
        if let icon { args["icon"] = icon }
        do {
            let _: Ack = try await featureMutation("exercises:updateExercise", args: args)
        } catch let error as ConvexError where error.isNetwork {
            // Keep the edit on the device; it replays in order when the connection returns.
            try queueExerciseUpdate(args, id: id, name: name, type: type, activations: activations, description: description, icon: icon)
            overviewCache[id] = nil
            historyCache[id] = nil
            return
        }
        overviewCache[id] = nil
        historyCache[id] = nil
        await reloadCatalog()
        await reloadSession()
    }

    /// Queued exercise edits, shown over the server copy until they sync.
    private func overlayQueuedExerciseEdits(_ rows: [CatalogExercise]) -> [CatalogExercise] {
        var rows = rows
        for write in pendingWorkoutWrites where write.path == "exercises:updateExercise" {
            guard let args = try? JSONSerialization.jsonObject(with: write.arguments) as? [String: Any],
                  let id = args["exerciseId"] as? String, let index = rows.firstIndex(where: { $0.id == id }),
                  let name = args["name"] as? String, let type = args["exerciseType"] as? String else { continue }
            var activations: [String: Int] = [:]
            for muscle in args["muscleActivations"] as? [[String: Any]] ?? [] {
                if let key = muscle["muscleGroupId"] as? String, let value = (muscle["activationPercent"] as? NSNumber)?.intValue {
                    activations[key] = value
                }
            }
            var row = localExercise(
                id: id, name: name, type: type, activations: activations,
                description: args["description"] as? String ?? "", icon: args["icon"] as? String ?? rows[index].icon
            )
            row.categories = rows[index].categories
            row.isArchived = rows[index].isArchived
            rows[index] = row
        }
        return rows
    }

    private func queueExerciseUpdate(_ args: [String: Any], id: String, name: String, type: String, activations: [String: Int], description: String, icon: String?) throws {
        var next = catalog
        if let index = next.firstIndex(where: { $0.id == id }) {
            var row = localExercise(id: id, name: name, type: type, activations: activations, description: description, icon: icon ?? next[index].icon)
            row.categories = next[index].categories
            row.isArchived = next[index].isArchived
            next[index] = row
        }
        try saveWorkoutEdit(session, writes: [.init("exercises:updateExercise", args)], catalog: next)
        catalogVersion += 1
        scheduleCacheSave()
    }

    // MARK: Session photo

    /// Uploads a JPEG as the workout's photo, replacing any earlier one.
    func uploadSessionPhoto(_ jpeg: Data) async throws {
        guard let localSessionId = session?.id else { throw ConvexError(message: "Start a session first.") }
        guard let sessionId = serverID(for: localSessionId) else { throw ConvexError(message: Self.stillSavingMessage, isPendingSync: true) }
        let uploadURL: String = try await request {
            try await self.client.mutation("sessions:generateSessionImageUploadUrl", args: ["sessionId": sessionId])
        }
        guard let url = URL(string: uploadURL) else { throw ConvexError(message: "Couldn't start the upload.") }
        var upload = URLRequest(url: url)
        upload.httpMethod = "POST"
        upload.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.upload(for: upload, from: jpeg)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let stored = try? JSONDecoder().decode(StoredFile.self, from: data) else {
            throw ConvexError(message: "The photo didn't upload. Try again.")
        }
        let imageUrl: String = try await queued {
            try await self.request {
                try await self.client.mutation(
                    "sessions:saveSessionImage",
                    args: ["sessionId": sessionId, "storageId": stored.storageId]
                )
            }
        }
        if session?.id == sessionId || session?.id == localSessionId {
            session?.imageUrl = imageUrl
            notify()
        }
    }

    func removeSessionPhoto() async throws {
        guard let localSessionId = session?.id else { return }
        guard let sessionId = serverID(for: localSessionId) else { throw ConvexError(message: Self.stillSavingMessage, isPendingSync: true) }
        let previous = session?.imageUrl
        session?.imageUrl = nil
        notify()
        do {
            try await queued {
                let _: Ack = try await self.request {
                    try await self.client.mutation("sessions:removeSessionImage", args: ["sessionId": sessionId])
                }
            }
        } catch {
            if session?.id == sessionId || session?.id == localSessionId {
                session?.imageUrl = previous
                notify()
            }
            throw error
        }
    }

    // MARK: Creating exercises

    /// Muscles by category, for picking a new exercise's muscles.
    func loadMuscleCategories() async throws -> [MuscleCategory] {
        let categories: [MuscleCategory] = try await request {
            try await self.client.query("exercises:listMuscleGroupsForPicker")
        }
        // Names let exercises created offline show their muscles before they sync.
        var names: [String: String] = [:]
        for muscle in categories.flatMap(\.muscles) { names[muscle.id] = muscle.name }
        if !names.isEmpty, names != muscleNames {
            muscleNames = names
            scheduleCacheSave()
        }
        return categories
    }

    /// SGym's AI estimate of the muscles an exercise works, keyed by muscle id.
    func estimateMuscles(name: String, muscles: [MuscleCategory.Muscle]) async throws -> [String: Int] {
        try AISettings.requireEnabled()
        let estimate: MuscleEstimate = try await request {
            try await self.client.action(
                "exerciseEstimation:estimateMuscleActivations",
                args: [
                    "name": name,
                    "muscles": muscles.map { ["id": $0.id, "name": $0.name] },
                ]
            )
        }
        if let diagnostic = estimate.diagnostic { throw ConvexError(message: diagnostic) }
        var result: [String: Int] = [:]
        for activation in estimate.activations { result[activation.muscleGroupId] = Int(activation.activationPercent.rounded()) }
        return result
    }

    /// Creates a catalog exercise, then reloads the catalog so search finds it.
    /// Returns its id. An existing exercise with the same name is reused.
    func createExercise(name: String, type: String, activations: [String: Int], description: String = "", icon: String? = nil) async throws -> String {
        var args: [String: Any] = ["name": name, "exerciseType": type]
        let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !description.isEmpty { args["description"] = description }
        if let icon { args["icon"] = icon }
        let muscles = activations.filter { $0.value > 0 }
            .sorted { $0.key < $1.key }
            .map { ["muscleGroupId": $0.key, "activationPercent": $0.value] as [String: Any] }
        if !muscles.isEmpty { args["muscleActivations"] = muscles }
        // Offline (or the connection drops mid-request): keep it on the device and sync it later.
        if hasNetworkStatus && isOffline {
            return try queueExerciseCreate(args, name: name, type: type, activations: activations, description: description, icon: icon)
        }
        let created: CreatedExercise
        do {
            created = try await request {
                try await self.client.mutation("exercises:createExercise", args: args)
            }
        } catch let error as ConvexError where error.isNetwork {
            return try queueExerciseCreate(args, name: name, type: type, activations: activations, description: description, icon: icon)
        }
        await loadCatalog()
        catalogVersion += 1
        notify()
        scheduleCacheSave()
        return created.id
    }

    private func queueExerciseCreate(_ args: [String: Any], name: String, type: String, activations: [String: Int], description: String, icon: String?) throws -> String {
        let id = Self.localId()
        let entry = localExercise(id: id, name: name, type: type, activations: activations, description: description, icon: icon)
        try saveWorkoutEdit(session, writes: [.init("exercises:createExercise", args, localID: id, resultKey: "_id")], catalog: catalog + [entry])
        catalogVersion += 1
        scheduleCacheSave()
        return id
    }

    /// A catalog row for an exercise that exists only on this device until it syncs.
    private func localExercise(id: String, name: String, type: String, activations: [String: Int], description: String, icon: String?) -> CatalogExercise {
        CatalogExercise(
            id: id,
            name: name,
            exerciseType: type,
            categories: [],
            activations: activations.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map {
                CatalogExercise.Activation(muscleName: muscleNames[$0.key] ?? $0.key, percent: Double($0.value))
            },
            isArchived: false,
            description: description.isEmpty ? nil : description,
            icon: icon
        )
    }

    struct DraftSuggestions: Decodable {
        struct Activation: Decodable { var muscleGroupId: String; var activationPercent: Int }
        var exerciseType: String
        var icon: String?
        var activations: [Activation]
    }
    func suggestExerciseDraft(name: String, muscles: [MuscleCategory.Muscle]) async throws -> DraftSuggestions {
        try AISettings.requireEnabled()
        return try await request {
            try await self.client.action("exerciseDraftSuggestions:suggest", args: [
                "name": name, "muscles": muscles.map { ["id": $0.id, "name": $0.name] },
                "icons": ExerciseFormOptions.icons.map { ["name": $0.name, "label": $0.label] },
            ])
        }
    }

    func generateDescription(name: String, type: String) async throws -> String {
        try AISettings.requireEnabled()
        struct Response: Decodable { var description: String }
        let response: Response = try await request {
            try await self.client.action("exerciseDescriptions:generate", args: ["name": name, "exerciseType": type])
        }
        return response.description
    }

    func cachedOverview(_ exerciseId: String) -> ExerciseOverview? {
        guard let cached = overviewCache[exerciseId] else { return nil }
        touchExerciseCache(exerciseId)
        scheduleCacheSave()
        return cached
    }

    /// Muscle use and leaderboard; only fetched when the page asks for them.
    func loadOverview(_ exerciseId: String) async throws -> ExerciseOverview {
        let response: ExerciseOverview?
        do {
            response = try await request {
                try await self.client.query("sessions:getExerciseOverview", args: ["exerciseId": exerciseId])
            }
        } catch let error as ConvexError where error.isNetwork {
            if let cached = cachedOverview(exerciseId) { return cached }
            throw error
        }
        guard let response else { throw ConvexError(message: "Could not load exercise details.") }
        overviewCache[exerciseId] = response
        touchExerciseCache(exerciseId)
        scheduleCacheSave()
        return response
    }

    func cachedHistory(_ exerciseId: String) -> [HistorySession]? {
        guard let cached = historyCache[exerciseId] else { return nil }
        touchExerciseCache(exerciseId)
        scheduleCacheSave()
        return cached
    }

    /// Completed sessions for an exercise. With `linkedSessionId` (your
    /// active linked workout), a partner's history: `linkedUserId`'s, or the
    /// first partner's. The server checks the link.
    func loadHistory(_ exerciseId: String, linkedSessionId: String? = nil, linkedUserId: String? = nil) async throws -> [HistorySession] {
        var args: [String: Any] = ["exerciseId": exerciseId, "includeHistory": true, "historyLimit": 24]
        if let linkedSessionId { args["linkedSessionId"] = linkedSessionId }
        if linkedSessionId != nil, let linkedUserId { args["linkedUserId"] = linkedUserId }
        let response: ProgressResponse?
        do {
            response = try await request {
                try await self.client.query("sessions:getExerciseProgress", args: args)
            }
        } catch let error as ConvexError where error.isNetwork && linkedSessionId == nil {
            // Offline: the last history we saved for this exercise, if any.
            if let cached = cachedHistory(exerciseId) { return cached }
            throw error
        }
        guard let response else { return [] }
        let sessions = response.rep_history.compactMap { row -> HistorySession? in
            let sets = row.sets.map(\.historySet).filter(\.isMeaningful)
            guard !sets.isEmpty, let date = Self.parseISO(row.date) else { return nil }
            return HistorySession(date: date, sets: sets)
        }
        if linkedSessionId == nil {
            historyCache[exerciseId] = sessions
            touchExerciseCache(exerciseId)
            scheduleCacheSave()
        }
        return sessions
    }

    // MARK: - Loading

    private func signInAndLoad() async {
        // A cached workout stays on screen while the app signs in.
        guard !journalRestoreFailed else { return }
        let showingCache = phase == .ready
        if isOffline {
            // Don't leave the launch screen up with nothing to wait for; reconnecting retries.
            if !showingCache, phase == .starting {
                phase = .failed("You're offline. SGym will finish loading when you reconnect.")
                notify()
            }
            return
        }
        if !showingCache {
            phase = .starting
            notify()
        }
        do {
            try await ensureToken()
            retryInitialRenewal = false
            renewalBackoff.reset()
            Analytics.identify(userId: convexUserId)
            live.token = client.token
            if UIApplication.shared.applicationState != .background { live.start() }
            // The account is confirmed: show the app now. The workout and lists load behind
            // it, so a slow request can't keep the launch screen up.
            if phase != .ready {
                phase = .ready
                notify()
            }
            async let lists: Void = loadLists()
            await syncPendingWorkout()
            await reloadSession()
            guard active else { return }
            if case .failed = phase { return }
            if phase != .ready {
                phase = .ready
                notify()
            }
            await lists
            notify()
            scheduleCacheSave()
        } catch {
            if active, tokens != nil, (error as? ConvexError)?.isNetwork == true {
                retryInitialRenewal = true
                renewalBackoff.recordFailure()
            }
            if showingCache, (error as? ConvexError)?.isNetwork == true { return }
            if error is CancellationError { return }
            fail(error.localizedDescription, needsSignIn: error is AuthExpired || (error as? ConvexError)?.needsSignIn == true)
        }
    }

    private func ensureToken() async throws {
        if tokens == nil {
            if let saved = try TokenKeychain.load(), AccountRecovery.canRestore(saved) {
                tokens = saved.tokens
                usingDefaultAccount = saved.isDefault
            }
        }
        if let tokens, !Self.isExpiring(tokens.token) {
            client.token = tokens.token
            live.token = tokens.token
            return
        }
        if let refresh = tokens?.refreshToken {
            do {
                try await refreshToken(refresh)
                return
            } catch {
                if let error = error as? ConvexError, error.isNetwork { throw error }
                if error is CancellationError { throw error }
                if signOutIfRefused(error) { throw ConvexError(message: Self.sessionExpiredMessage, needsSignIn: true) }
                throw ConvexError(message: "SGym couldn't renew your session. Try again in a moment.")
            }
        }
        throw ConvexError(message: "Please sign in again.", needsSignIn: true)
    }

    private func refreshToken(_ refresh: String) async throws {
        let task: Task<AuthTokens, Error>
        if let current = refreshTask {
            task = current
        } else {
            task = Task {
                let response: SignInResponse = try await ConvexClient(deployment: self.deployment, configuration: self.client.configuration).action(
                    "auth:signIn", args: ["refreshToken": refresh]
                )
                guard let tokens = response.tokens else {
                    // Convex Auth answers an invalid or reused refresh token with no session.
                    throw ConvexError(message: "Sign in did not return a session.", isRejected: true)
                }
                return tokens
            }
            refreshTask = task
        }
        // A newer renewal may have started while this one was awaited; only clear our own.
        defer { if refreshTask == task { refreshTask = nil } }
        let renewed = try await task.value
        // A renewal must stay on the same account.
        if let current = tokens.flatMap({ Self.cacheKey($0.token) }),
           let next = Self.cacheKey(renewed.token), next != current {
            throw ConvexError(message: "The renewed session belongs to a different account.", isRejected: true)
        }
        try saveRefreshedSession(renewed)
    }

    private func saveRefreshedSession(_ tokens: AuthTokens) throws {
        guard active else { throw CancellationError() }
        try TokenKeychain.save(tokens, isDefault: usingDefaultAccount)
        self.tokens = tokens
        client.token = tokens.token
        live.token = tokens.token
    }

    /// The live connection's token was rejected; get a new one, which reconnects it.
    private func renewToken() async {
        guard active else { return }
        if let refresh = tokens?.refreshToken {
            do { try await refreshToken(refresh); return }
            catch {
                if let network = error as? ConvexError, network.isNetwork { return }
                if signOutIfRefused(error) { return }
            }
        }
        phase = .failed("Your session expired. Please sign in again.")
        notify()
    }

    private func fail(_ message: String, needsSignIn: Bool = false) {
        failureNeedsSignIn = needsSignIn
        phase = .failed(message)
        notify()
    }

    private var renewalBackoff = SessionRenewalBackoff()
    private var retryInitialRenewal = false

    /// Renews the session before the access token runs out, so no request or live connection meets an
    /// expired one. Failures are retried later; only a refused refresh token signs out.
    func renewTokenAheadOfExpiry() async {
        guard active, !isOffline, renewalBackoff.remaining() <= 0 else { return }
        if retryInitialRenewal {
            retryInitialRenewal = false
            await signInAndLoad()
            return
        }
        guard phase == .ready, let before = tokens, SessionRenewal.isDueForRenewal(jwt: before.token) else { return }
        await renewToken()
        if let after = tokens, after.refreshToken != before.refreshToken {
            renewalBackoff.reset()
        } else if active {
            renewalBackoff.recordFailure()
        }
    }

    /// The live session, in one request when its id is already known.
    private func fetchSession() async throws -> WorkoutSession? {
        // A workout only on this device has no server row to read yet; the
        // unfinished-session lookup below covers it.
        if let id = session.flatMap({ serverID(for: $0.id) }) {
            let loaded: WorkoutSession? = try await request {
                try await self.client.query("sessions:getMineByIdWithSets", args: ["sessionId": id])
            }
            if let loaded, loaded.status == nil || loaded.status == "active" { return loaded }
        }
        let unfinished: UnfinishedSession = try await request {
            try await self.client.query("home:unfinishedSession")
        }
        guard unfinished.hasUnfinished, let id = unfinished.session?.id else { return nil }
        return try await request {
            try await self.client.query("sessions:getMineByIdWithSets", args: ["sessionId": id])
        }
    }

    private func reloadSession() async {
        guard active, !isOffline, !journalRestoreFailed else { return }
        let generation = writeGeneration
        do {
            let fetched = try await fetchSession()
            guard active, generation == writeGeneration else { return }
            applyFetched(fetched)
        } catch {
            if (error as? ConvexError)?.isNetwork == true { return }
            if session == nil, phase == .ready {
                phase = .failed(error.localizedDescription)
                notify()
            }
        }
    }

    private func applyFetched(_ fetched: WorkoutSession?) {
        // Queued writes changed the session locally; a result from before they land would undo them.
        // The refresh after the last write picks up anything skipped here.
        guard !journalRestoreFailed, writes == 0, pendingWorkoutWrites.isEmpty, workoutSyncTask == nil else { return }
        guard let fetched else {
            if session != nil {
                session = nil
                plannedSuggestions = [:]
                if let account = workoutJournalAccountKey {
                    try? workoutJournal.save(.init(session: nil, links: localToServer, catalog: catalog, plannedSuggestions: plannedSuggestions), account: account)
                }
                notify()
                scheduleCacheSave()
            }
            return
        }
        let loaded = localized(fetched)
        guard loaded != session else { return }
        if session?.id != loaded.id { plannedSuggestions = [:] }
        session = loaded
        if let account = workoutJournalAccountKey {
            do { try workoutJournal.save(.init(session: session, links: localToServer, catalog: catalog, plannedSuggestions: plannedSuggestions), account: account) }
            catch { workoutSyncError = "Couldn’t update the saved workout on this device." }
        }
        notify()
        scheduleCacheSave()
    }

    // MARK: - Live updates

    private func receiveUnfinished(_ update: ConvexLiveSync.Update) {
        guard active, case .value(let data) = update,
              let unfinished = try? JSONDecoder().decode(UnfinishedSession.self, from: data) else { return }
        let id = unfinished.hasUnfinished ? unfinished.session?.id : nil
        guard id != liveSessionId else { return }
        let ended = liveSessionId != nil && id == nil
        liveSessionId = id
        subscribeToLiveSession(id)
        if id == nil, phase == .ready { applyFetched(nil) }
        if ended { Task { await self.loadWeekly(); self.notify() } }
    }

    private func subscribeToLiveSession(_ id: String?) {
        if let query = liveSessionQuery { live.unsubscribe(query) }
        liveSessionQuery = nil
        if let id {
            liveSessionQuery = live.subscribe("sessions:getMineByIdWithSets", args: ["sessionId": id]) { [weak self] update in
                self?.receiveSession(update, id: id)
            }
        }
    }

    private func receiveSession(_ update: ConvexLiveSync.Update, id: String) {
        guard active, id == liveSessionId, phase == .ready, case .value(let data) = update else { return }
        // `null` means the session is gone or not ours.
        guard let fetched = try? JSONDecoder().decode(WorkoutSession.self, from: data) else {
            if String(data: data, encoding: .utf8) == "null" { applyFetched(nil) }
            return
        }
        if fetched.status != nil, fetched.status != "active" { return }
        applyFetched(fetched)
    }

    /// Catalog, recent exercises and weekly stats, fetched side by side.
    private func loadLists() async {
        async let catalog: Void = loadCatalog()
        async let recent: Void = loadRecent()
        async let weekly: Void = loadWeekly()
        async let others: Void = loadOthersDoing()
        async let profile: Void = loadAnatomy()
        _ = await (catalog, recent, weekly, others, profile)
        prefetchRecentHistories()
    }

    /// Exercises done in the last two weeks, most recent first.
    private var recentlyDoneExerciseIds: [String] {
        let cutoff = (Date().timeIntervalSince1970 - Self.recentHistoryWindow) * 1000
        return lastUsed.filter { $0.value >= cutoff }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map(\.key)
    }

    /// Fetches, in the background, the history of each exercise done in the
    /// last two weeks that the device cache lacks or that misses its latest
    /// session. Opening one of those exercises then draws its chart at once.
    private func prefetchRecentHistories() {
        guard active, !isOffline, tokens != nil else { return }
        let due = recentlyDoneExerciseIds.filter { id in
            guard let used = lastUsed[id] else { return false }
            if let through = historyPrefetchedThrough[id], through >= used { return false }
            // History dates are session start times, like `lastUsed`.
            guard let newest = historyCache[id]?.map(\.date).max() else { return true }
            return newest.timeIntervalSince1970 * 1000 < used - 1000
        }
        guard !due.isEmpty else { return }
        historyPrefetch?.cancel()
        historyPrefetch = Task { [weak self] in
            // Let the launch requests go first.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            for id in due {
                guard let self, !Task.isCancelled, self.active, !self.isOffline else { return }
                let used = self.lastUsed[id]
                guard (try? await self.loadHistory(id)) != nil, let used else { continue }
                self.historyPrefetchedThrough[id] = used
            }
        }
    }

    private func loadAnatomy() async {
        if let profile: UserProfile = try? await featureQuery("users:me") {
            BodyMapPreference.current = BodyMapGender(profileValue: profile.gender)
        }
    }

    func installLinkedSession(_ linked: AuthTokens) throws {
        let current = workoutJournalAccountKey
        let owner = Self.jwtClaims(linked.token)?["sub"] as? String
        let linkedOwner = owner?.split(separator: "|").first.map { Account.scoped("user:\($0)", deployment: deployment) }
        guard let current, linkedOwner == current else {
            throw ConvexError(message: "That sign-in belongs to a different account. Your current account has been kept.")
        }
        try saveRefreshedSession(linked)
    }

    private func loadOthersDoing() async {
        guard let rows: [OthersExercise] = try? await request({
            try await self.client.query("sessions:recentExercisesFromOthers", args: ["hours": 12, "limit": 12])
        }) else { return }
        if rows != othersDoing {
            othersDoing = rows
            catalogVersion += 1
        }
    }

    private func loadCatalog() async {
        do {
            let payload: [CatalogPayload] = try await request {
                try await self.client.query("exercises:listAllExercisesWithCategoriesAndActivations")
            }
            // Exercises created or edited offline stay listed until their queued change syncs.
            let pending = catalog.filter { Self.isLocal($0.id) }
            let loaded = overlayQueuedExerciseEdits(payload.map(\.exercise).filter { !$0.isArchived } + pending)
            if loaded != catalog {
                catalog = loaded
                catalogVersion += 1
            }
            catalogReady = true
        } catch {
            catalogReady = !catalog.isEmpty
        }
    }

    /// Weekly targets and this week's muscle usage for the overview card.
    private func loadWeekly() async {
        let timeZone = TimeZone.current.identifier
        async let targets: [WeeklyTarget]? = try? request {
            try await self.client.query("home:recommendedToTrain", args: ["timeZone": timeZone])
        }
        async let usage: [MuscleUsage]? = try? request {
            try await self.client.query("home:muscleUsageSummary", args: ["timeZone": timeZone])
        }
        let confirmedTargets = await targets
        let confirmedUsage = await usage
        if let targets = confirmedTargets {
            weeklyTargets = targets
            WorkoutReminders.shared.update(targets: targets)
        }
        if let usage = confirmedUsage { weekMuscleUsage = usage }
        if confirmedTargets != nil, confirmedUsage != nil {
            TrainingWidgetBridge.save(store: self, usage: weekMuscleUsage, targets: weeklyTargets, streak: nil, title: nil)
        }
    }

    private func loadRecent() async {
        do {
            let rows: [RecentExercise] = try await request {
                try await self.client.query("home:recentExercises", args: ["days": 90])
            }
            var ranks: [String: Int] = [:]
            var times: [String: Double] = [:]
            for (index, row) in rows.enumerated() where ranks[row.id] == nil {
                ranks[row.id] = index
                times[row.id] = row.lastUsedAt
            }
            if ranks != recent || times != lastUsed {
                recent = ranks
                lastUsed = times
                catalogVersion += 1
            }
        } catch {
            if recent.isEmpty == false { return }
        }
    }

    // MARK: - Durable workout outbox

    /// Synchronous atomic persistence is the acknowledgement for a local edit.
    /// If disk saving fails, neither the visible draft nor the outbox changes.
    private func saveWorkoutEdit(_ draft: WorkoutSession?, writes additions: [WorkoutJournal.Write], catalog nextCatalog: [CatalogExercise]? = nil,
                                 plannedSuggestions nextPlanned: [String: [SuggestedSet]]? = nil) throws {
        guard active, let account = workoutJournalAccountKey else { throw ConvexError(message: "Sign in before recording a workout.") }
        guard !journalRestoreFailed else { throw ConvexError(message: "Your saved workout couldn’t be read. It has been kept on this device; no changes have been overwritten.") }
        let next = pendingWorkoutWrites + additions
        let catalogToSave = nextCatalog ?? catalog
        let plannedToSave = draft == nil ? [:] : (nextPlanned ?? plannedSuggestions)
        try workoutJournal.save(.init(session: draft, writes: next, links: localToServer, catalog: catalogToSave, plannedSuggestions: plannedToSave), account: account)
        session = draft
        if nextPlanned != nil { plannedSuggestions = plannedToSave }
        if let nextCatalog { catalog = nextCatalog }
        pendingWorkoutWrites = next
        writeGeneration &+= 1
        notify()
    }

    func restoreWorkoutJournal() throws {
        guard let account = workoutJournalAccountKey else { return }
        let state: WorkoutJournal.State?
        do { state = try workoutJournal.load(account: account); journalRestoreFailed = false }
        catch { journalRestoreFailed = true; throw error }
        guard let saved = state else { return }
        pendingWorkoutWrites = saved.writes
        plannedSuggestions = saved.session == nil ? [:] : (saved.plannedSuggestions ?? plannedSuggestions)
        localToServer = saved.links
        serverToLocal = saved.links.reduce(into: [:]) { $0[$1.value] = $1.key }
        if catalog.isEmpty, let savedCatalog = saved.catalog {
            catalog = savedCatalog
            catalogReady = !catalog.isEmpty
            catalogVersion += 1
        }
        // The journal is written before the debounced cache. A saved nil
        // means a workout was cleared, even if the older cache still has it.
        session = saved.session
        phase = .ready
    }

    func syncPendingWorkout() async {
        if let task = workoutSyncTask { await task.value; return }
        guard active, !isOffline, !pendingWorkoutWrites.isEmpty, workoutSyncError == nil else { return }
        workoutRetryTask?.cancel()
        workoutSyncTask = Task { [weak self] in await self?.drainWorkoutWrites() }
        notify()
        await workoutSyncTask?.value
        workoutSyncTask = nil
        if pendingWorkoutWrites.isEmpty {
            retryDelay = 2
            syncFailures = 0
            await reloadSession()
            scheduleCacheSave()
        }
        notify()
    }

    private func drainWorkoutWrites() async {
        var changedExerciseRows = false
        defer {
            // The old query can still deliver intermediate snapshots after the
            // HTTP writes return. Subscribe again before accepting live updates.
            if changedExerciseRows, active, let liveSessionId { subscribeToLiveSession(liveSessionId) }
        }
        while active, !Task.isCancelled, !isOffline, let write = pendingWorkoutWrites.first, let account = workoutJournalAccountKey {
            do {
                if tokens != nil { try await ensureToken() }
                var args = try write.resolved(using: localToServer)
                let sessionID = args.removeValue(forKey: "sessionId") as? String
                // Only removal carries an extra session id for idempotent retry.
                if write.path != "sessions:removeExerciseFromSession", let sessionID { args["sessionId"] = sessionID }
                let result: WorkoutWriteResult
                do {
                    if write.path == "plannedWorkouts:archiveMine" {
                        let acknowledgement: WorkoutWriteResult? = try await request { try await self.client.mutation(write.path, args: args) }
                        result = acknowledgement ?? WorkoutWriteResult()
                    } else {
                        result = try await request { try await self.client.mutation(write.path, args: args) }
                    }
                } catch {
                    // Removal isn't idempotent on the server. A lost successful
                    // response is acknowledged only after an owned-session read
                    // proves that exact row is absent.
                    if write.path == "sessions:removeExerciseFromSession", let sessionID,
                       let rowID = args["sessionExerciseId"] as? String,
                       let fresh: WorkoutSession = try? await featureQuery("sessions:getMineByIdWithSets", args: ["sessionId": sessionID]),
                       !fresh.exercises.contains(where: { $0.id == rowID }) {
                        result = try JSONDecoder().decode(WorkoutWriteResult.self, from: Data("{}".utf8))
                    } else if (error as? ConvexError)?.isRejected == true {
                        guard active, !Task.isCancelled, workoutJournalAccountKey == account else { return }
                        try discardRejectedWorkoutWrite(write, account: account)
                        if write.path.hasPrefix("exercises:") { await loadCatalog() }
                        continue
                    } else {
                        throw error
                    }
                }
                guard active, !Task.isCancelled, workoutJournalAccountKey == account else { return }
                var links = localToServer
                var draft = session
                var nextCatalog = catalog
                if let localID = write.localID, let key = write.resultKey {
                    guard let remote = result.ids[key] else { throw ConvexError(message: "The server did not confirm this workout change. Tap Retry to sync again.") }
                    links[localID] = remote
                    if draft?.id == localID { draft?.id = remote; partnerCheckedAt = nil }
                    // An exercise created offline takes its server id; later queued writes resolve through `links`.
                    nextCatalog = nextCatalog.map { row in
                        guard row.id == localID else { return row }
                        var synced = row
                        synced.id = remote
                        return synced
                    }
                }
                let remaining = Array(pendingWorkoutWrites.dropFirst())
                if remaining.isEmpty, draft == nil { links = [:] }
                try workoutJournal.save(.init(session: draft, writes: remaining, links: links, catalog: nextCatalog, plannedSuggestions: plannedSuggestions), account: account)
                localToServer = links
                serverToLocal = links.reduce(into: [:]) { $0[$1.value] = $1.key }
                session = draft
                if nextCatalog != catalog { catalogVersion += 1 }
                catalog = nextCatalog
                pendingWorkoutWrites = remaining
                writeGeneration &+= 1
                if write.path == "sessions:addExerciseToSession" || write.path == "sessions:removeExerciseFromSession" {
                    changedExerciseRows = true
                }
                if FastHealthExport.enabled, write.path == "sessions:commitWorkoutSnapshot",
                   args["complete"] as? Bool == true, let completedID = args["sessionId"] as? String {
                    // Export only after Convex acknowledges completion. Health errors never
                    // roll back or repeat an already committed workout mutation.
                    do {
                        let completed: WorkoutSession = try await featureQuery("sessions:getMineByIdWithSets", args: ["sessionId": completedID])
                        _ = try await FastHealthExport.save(completed, namespace: healthSyncNamespace)
                    } catch { featureNotice = "Workout saved. Apple Health: \(error.localizedDescription)" }
                }
            } catch {
                guard active, !Task.isCancelled else { return }
                if (error as? ConvexError)?.isNetwork == true {
                    let delay = retryDelay
                    retryDelay = min(60, retryDelay * 2)
                    workoutRetryTask = Task { [weak self] in
                        try? await Task.sleep(for: .seconds(delay))
                        guard !Task.isCancelled else { return }
                        await self?.syncPendingWorkout()
                    }
                } else {
                    workoutSyncError = error.localizedDescription
                    scheduleSyncRecovery()
                }
                notify()
                return
            }
        }
    }

    /// A sync that failed for a reason other than being offline (a server error
    /// during a deploy, an unreadable reply) usually clears by itself. Try again
    /// with a growing pause; after a few tries wait for the person to retry, a
    /// reconnect or the app coming forward.
    private static let maxAutomaticSyncRetries = 6

    private func scheduleSyncRecovery() {
        syncFailures += 1
        guard syncFailures <= Self.maxAutomaticSyncRetries else { return }
        let delay = retryDelay
        retryDelay = min(60, retryDelay * 2)
        workoutRetryTask?.cancel()
        workoutRetryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.active else { return }
            self.workoutSyncError = nil
            self.notify()
            await self.syncPendingWorkout()
        }
    }

    /// A rejected producer cannot supply IDs to later writes. Drop only its
    /// dependent chain, preserving unrelated edits and checkpointing before
    /// changing memory. Transport, auth and ambiguous responses never get here.
    private func discardRejectedWorkoutWrite(_ rejected: WorkoutJournal.Write, account: String,
                                             notice: String = "A workout change could not be saved. It and any changes that depended on it were removed. Other changes will continue syncing.") throws {
        guard pendingWorkoutWrites.first?.id == rejected.id else { return }
        var unavailable = Set<String>()
        if let id = rejected.localID { unavailable.insert(id) }
        var remaining: [WorkoutJournal.Write] = []
        for write in pendingWorkoutWrites.dropFirst() {
            if try write.references(any: unavailable) {
                if let id = write.localID { unavailable.insert(id) }
            } else {
                remaining.append(write)
            }
        }
        var draft = session
        if let id = draft?.id, unavailable.contains(id) { draft = nil }
        if var current = draft {
            current.exercises.removeAll { unavailable.contains($0.id) || unavailable.contains($0.exerciseId) }
            for index in current.exercises.indices {
                current.exercises[index].sets.removeAll { unavailable.contains($0.id) }
            }
            draft = current
        }
        let nextCatalog = catalog.filter { !unavailable.contains($0.id) }
        let nextSuggestions = draft == nil ? [:] : plannedSuggestions
        try workoutJournal.save(.init(session: draft, writes: remaining, links: localToServer, catalog: nextCatalog, plannedSuggestions: nextSuggestions), account: account)
        session = draft
        pendingWorkoutWrites = remaining
        if catalog != nextCatalog { catalogVersion += 1 }
        catalog = nextCatalog
        plannedSuggestions = nextSuggestions
        writeGeneration &+= 1
        // Unlike workoutSyncError, a rejected edit must not block the next write.
        featureNotice = notice
        notify()
    }

    // MARK: Unsynced workout recovery

    /// Saved changes the server hasn't acknowledged, with the one holding the rest back.
    var unsyncedWork: UnsyncedWork? {
        guard let first = pendingWorkoutWrites.first else { return nil }
        return UnsyncedWork(
            blockedID: first.id,
            writeCount: pendingWorkoutWrites.count,
            blockedTitle: WorkoutWriteDescription.title(for: first.path),
            error: workoutSyncError,
            isOffline: isOffline,
            isSyncing: workoutSyncTask != nil
        )
    }

    /// What Home's Start button should do now. See `StartDecision`.
    var startDecision: StartDecision {
        var failure: String?
        if case .failed(let message) = phase { failure = message }
        return StartDecision.make(.init(
            hasWorkout: session != nil,
            isLoading: phase == .starting,
            failure: failure,
            failureNeedsSignIn: failureNeedsSignIn,
            journalUnreadable: journalRestoreFailed,
            unsynced: unsyncedWork
        ))
    }

    /// Drops the oldest unsynced change and anything that depends on it, after
    /// the person confirmed. Everything else stays queued and keeps syncing.
    func discardBlockedWorkoutWrite(expectedID: UUID) throws {
        guard workoutSyncTask == nil else {
            throw ConvexError(message: "This change is syncing. Wait for it to finish, then try again.")
        }
        guard let blocked = pendingWorkoutWrites.first, blocked.id == expectedID,
              let account = workoutJournalAccountKey, !journalRestoreFailed else {
            throw ConvexError(message: "The pending change has changed. Review the current sync status and try again.")
        }
        let title = WorkoutWriteDescription.title(for: blocked.path)
        try discardRejectedWorkoutWrite(blocked, account: account, notice: "Discarded an unsynced change: \(title). Other changes will continue syncing.")
        resetSyncFailure()
        Task {
            if pendingWorkoutWrites.isEmpty { await reloadSession() } else { await syncPendingWorkout() }
        }
    }

    // MARK: - Write queue

    /// Runs writes one at a time, in the order they were made. After the last one,
    /// a single refresh confirms the local state against the server.
    private func queued<T>(_ body: @escaping () async throws -> T) async throws -> T {
        writes += 1
        writeGeneration &+= 1
        let previous = writeTail
        let task = Task { @MainActor in
            await previous?.value
            return try await body()
        }
        writeTail = Task { _ = await task.result }
        do {
            let value = try await task.value
            finishWrite()
            return value
        } catch {
            finishWrite()
            throw error
        }
    }

    private func finishWrite() {
        writes -= 1
        writeGeneration &+= 1
        guard writes == 0 else { return }
        Task {
            guard self.active else { return }
            await self.reloadSession()
            self.scheduleCacheSave()
        }
    }

    private func serverId(_ id: String) throws -> String {
        if let mapped = localToServer[id] { return mapped }
        guard !Self.isLocal(id) else { throw ConvexError(message: "An earlier change didn't save.") }
        return id
    }

    /// Swaps server ids back to the local ids screens already hold.
    private func localized(_ fetched: WorkoutSession) -> WorkoutSession {
        guard !serverToLocal.isEmpty else { return fetched }
        var session = fetched
        for index in session.exercises.indices {
            if let local = serverToLocal[session.exercises[index].id] { session.exercises[index].id = local }
            for setIndex in session.exercises[index].sets.indices {
                if let local = serverToLocal[session.exercises[index].sets[setIndex].id] {
                    session.exercises[index].sets[setIndex].id = local
                }
            }
        }
        return session
    }

    /// The session as the server knows it, for the disk cache; nil while a write is unconfirmed.
    private func withServerIds(_ local: WorkoutSession) -> WorkoutSession? {
        var session = local
        for index in session.exercises.indices {
            guard let id = try? serverId(session.exercises[index].id) else { return nil }
            session.exercises[index].id = id
            for setIndex in session.exercises[index].sets.indices {
                guard let setId = try? serverId(session.exercises[index].sets[setIndex].id) else { return nil }
                session.exercises[index].sets[setIndex].id = setId
            }
        }
        return session
    }

    private static func localId() -> String { "local-\(UUID().uuidString)" }
    /// Device time for a set edit, in milliseconds. Queued edits keep the time they were made.
    private static func editTime() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }
    private static func isLocal(_ id: String) -> Bool { id.hasPrefix("local-") }

    // MARK: - Disk cache

    private func touchExerciseCache(_ exerciseId: String) {
        exerciseCacheAccess[exerciseId] = Date()
        trimExerciseCaches()
    }

    private func trimExerciseCaches() {
        let ids = Set(historyCache.keys).union(overviewCache.keys)
        exerciseCacheAccess = exerciseCacheAccess.filter { ids.contains($0.key) }
        guard ids.count > Self.exerciseCacheLimit else { return }
        // Exercises done in the last two weeks stay cached before older ones.
        let recentlyDone = Set(recentlyDoneExerciseIds)
        let retained = Set(ids.sorted {
            let lhsRecent = recentlyDone.contains($0), rhsRecent = recentlyDone.contains($1)
            if lhsRecent != rhsRecent { return lhsRecent }
            let lhs = exerciseCacheAccess[$0] ?? .distantPast
            let rhs = exerciseCacheAccess[$1] ?? .distantPast
            return lhs == rhs ? $0 < $1 : lhs > rhs
        }.prefix(Self.exerciseCacheLimit))
        historyCache = historyCache.filter { retained.contains($0.key) }
        overviewCache = overviewCache.filter { retained.contains($0.key) }
        exerciseCacheAccess = exerciseCacheAccess.filter { retained.contains($0.key) }
    }

    private func restoreFromDisk() {
        guard let saved = try? TokenKeychain.load(), AccountRecovery.canRestore(saved), let rawKey = Self.cacheKey(saved.tokens.token) else { return }
        let key = Account.scoped(rawKey, deployment: deployment)
        tokens = saved.tokens
        BodyMapPreference.activate(account: workoutJournalAccountKey)
        usingDefaultAccount = saved.isDefault
        // Screens can load as soon as the cache shows; send their requests as
        // this account. An expired token is renewed on its first rejection.
        client.token = saved.tokens.token
        live.token = saved.tokens.token
        if let snapshot = DiskCache.load(), (snapshot.account == key || snapshot.account == legacyAccountCacheKey) {
            session = snapshot.session
            plannedSuggestions = snapshot.plannedSuggestions ?? [:]
            catalog = snapshot.catalog
            recent = snapshot.recent
            lastUsed = snapshot.lastUsed
            weeklyTargets = snapshot.weeklyTargets
            weekMuscleUsage = snapshot.weekMuscleUsage
            historyCache = snapshot.history ?? [:]
            overviewCache = snapshot.overview ?? [:]
            exerciseCacheAccess = snapshot.exerciseCacheAccess ?? [:]
            trimExerciseCaches()
            muscleNames = snapshot.muscleNames ?? [:]
            pastWorkouts = snapshot.pastWorkouts ?? [:]
            catalogReady = !catalog.isEmpty
            catalogVersion += 1
            phase = .ready
        }
        do { try restoreWorkoutJournal() }
        catch { phase = .failed("Couldn’t restore unsynced workout changes. Your saved draft has been kept on this device.") }
        notify()
    }

    private func scheduleCacheSave() {
        guard active, tokens != nil, writes == 0, pendingWorkoutWrites.isEmpty, let key = accountCacheKey else { return }
        cacheSave?.cancel()
        cacheSave = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let self, !Task.isCancelled, self.active, self.writes == 0, self.pendingWorkoutWrites.isEmpty else { return }
            let snapshot = DiskCache.Snapshot(
                account: key,
                session: self.session.flatMap(self.withServerIds),
                catalog: self.catalog,
                recent: self.recent,
                lastUsed: self.lastUsed,
                weeklyTargets: self.weeklyTargets,
                weekMuscleUsage: self.weekMuscleUsage,
                plannedSuggestions: self.plannedSuggestions,
                history: self.historyCache,
                overview: self.overviewCache,
                muscleNames: self.muscleNames,
                pastWorkouts: self.pastWorkouts,
                exerciseCacheAccess: self.exerciseCacheAccess
            )
            await Task.detached(priority: .utility) { DiskCache.save(snapshot) }.value
        }
    }

    /// The signed-in user, from the token's `sub` claim.
    private static func cacheKey(_ jwt: String) -> String? {
        (jwtClaims(jwt)?["sub"] as? String)?.split(separator: "|").first.map { "user:\($0)" }
    }

    // MARK: - Helpers

    private func request<T>(_ body: () async throws -> T) async throws -> T {
        guard active else { throw CancellationError() }
        do {
            let result = try await body()
            guard active else { throw CancellationError() }
            return result
        } catch is AuthExpired {
            guard active else { throw CancellationError() }
            guard let refresh = tokens?.refreshToken else {
                fail("Please sign in again.", needsSignIn: true)
                throw ConvexError(message: "Please sign in again.", needsSignIn: true)
            }
            do { try await refreshToken(refresh) }
            catch {
                if let network = error as? ConvexError, network.isNetwork { throw network }
                if error is CancellationError { throw error }
                if signOutIfRefused(error) { throw ConvexError(message: Self.sessionExpiredMessage, needsSignIn: true) }
                throw ConvexError(message: "SGym couldn't renew your session. Try again in a moment.")
            }
            guard active else { throw CancellationError() }
            let result = try await body()
            guard active else { throw CancellationError() }
            return result
        }
    }

    private func metricArgs(kind: String, reps: Double, load: Double, weightLb: Double = 0) -> [String: Any] {
        switch kind {
        case "holds":
            ["kind": "holds", "durationSeconds": reps, "quality": load > 0 ? load : 100, "weightLb": weightLb]
        case "cardio":
            ["kind": "cardio", "durationMinutes": reps, "distanceMiles": load]
        case "activity":
            load > 0
                ? ["kind": "activity", "durationMinutes": reps, "effort": load]
                : ["kind": "activity", "durationMinutes": reps]
        default:
            ["kind": "strength", "reps": reps, "weightLb": load]
        }
    }

    private func notify() {
        guard !notificationScheduled else { return }
        notificationScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.notificationScheduled = false
            guard self.active else { return }
            // Snapshot ids so observers may safely unsubscribe during delivery.
            for id in Array(self.observers.keys) { self.observers[id]?() }
        }
    }

    private static func isExpiring(_ jwt: String) -> Bool {
        guard let expiry = jwtExpiry(jwt) else { return true }
        return expiry.timeIntervalSinceNow < 60
    }

    private static func jwtExpiry(_ jwt: String) -> Date? {
        let claims = jwtClaims(jwt)
        let exp = (claims?["exp"] as? Double) ?? (claims?["exp"] as? Int).map(Double.init)
        return exp.map { Date(timeIntervalSince1970: $0) }
    }

    private static func jwtClaims(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload.append("=") }
        guard let data = Data(base64Encoded: payload) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static let fractionalISO: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plainISO: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func parseISO(_ value: String) -> Date? {
        fractionalISO.date(from: value) ?? plainISO.date(from: value)
    }
}

/// Mutations return objects, ids, or null. Acknowledgments intentionally
/// discard the payload, including Convex's explicit null result.
struct Ack: Decodable {
    init(from decoder: Decoder) throws {}
}

private struct ExerciseIconJob: Decodable {
    var id: String
    var name: String
    var status: String
    var error: String?
}

private struct CatalogPayload: Decodable {
    var id: String
    var name: String
    var exerciseType: String
    var isArchived: Bool
    var icon: String?
    var description: String?
    var ukrainian: CatalogExercise.Translation?
    var categories: [String]
    var muscleActivations: [Activation]

    struct Activation: Decodable {
        var muscleName: String
        var activationPercent: Double
    }

    var exercise: CatalogExercise {
        CatalogExercise(
            id: id,
            name: name,
            exerciseType: exerciseType,
            categories: categories,
            activations: muscleActivations.map {
                CatalogExercise.Activation(muscleName: $0.muscleName, percent: $0.activationPercent)
            },
            isArchived: isArchived,
            description: description,
            icon: icon,
            ukrainian: ukrainian
        )
    }
}

private extension SetMetrics {
    init(args: [String: Any]) {
        func number(_ key: String) -> Double {
            if let value = args[key] as? Double { return value }
            if let value = args[key] as? Int { return Double(value) }
            return 0
        }
        kind = args["kind"] as? String ?? "strength"
        reps = number("reps")
        weightLb = number("weightLb")
        durationMinutes = number("durationMinutes")
        durationSeconds = number("durationSeconds")
        distanceMiles = number("distanceMiles")
        effort = number("effort")
        quality = number("quality")
    }
}

private extension SessionExercise {
    init(id: String, exerciseId: String, name: String, exerciseType: String, order: Int, sets: [SessionSet]) {
        self.id = id
        self.exerciseId = exerciseId
        self.name = name
        self.exerciseType = exerciseType
        self.order = order
        self.sets = sets
    }
}

/// Plans already added to a workout, keyed by every id that workout has used.
/// The suggestion card reads this so a plan does not return for that session
/// after the screen is left, the app relaunches, or sync replaces the local id.
/// The undo toast still archives the plan on the server once it expires; this
/// record is what keeps the card hidden if that archive has not landed yet.
enum AppliedSessionPlans {
    private static let key = "FastGym.appliedSessionPlans"
    private static let sessionLimit = 30

    static func sessionIDs(_ sessionID: String, localToServer: [String: String], serverToLocal: [String: String]) -> [String] {
        var keys = [sessionID]
        if let server = localToServer[sessionID], server != sessionID, !keys.contains(server) { keys.append(server) }
        if let local = serverToLocal[sessionID], local != sessionID, !keys.contains(local) { keys.append(local) }
        if let local = localToServer.first(where: { $0.value == sessionID })?.key, !keys.contains(local) { keys.append(local) }
        return keys
    }

    static func contains(_ planID: String, sessionIDs: [String]) -> Bool {
        let map = stored
        return sessionIDs.contains { map[$0]?.contains(planID) == true }
    }

    static func containsAny(sessionIDs: [String]) -> Bool {
        let map = stored
        return sessionIDs.contains { map[$0]?.isEmpty == false }
    }

    static func remember(_ planID: String, sessionIDs: [String]) {
        // Ad hoc Coach plans have no saved ID, but still fill the workout's plan slot.
        var map = stored
        for id in sessionIDs where !id.isEmpty {
            var plans = map[id] ?? []
            if !plans.contains(planID) { plans.append(planID) }
            map[id] = plans
        }
        if map.count > sessionLimit {
            let keep = Set(sessionIDs)
            for id in Array(map.keys) where !keep.contains(id) {
                map[id] = nil
                if map.count <= sessionLimit { break }
            }
        }
        stored = map
    }

    static func forget(_ planID: String, sessionIDs: [String]) {
        var map = stored
        for id in sessionIDs {
            guard var plans = map[id] else { continue }
            plans.removeAll { $0 == planID }
            map[id] = plans.isEmpty ? nil : plans
        }
        stored = map
    }

    private static var stored: [String: [String]] {
        get {
            guard let raw = UserDefaults.standard.dictionary(forKey: key) else { return [:] }
            var map: [String: [String]] = [:]
            for (id, value) in raw {
                if let plans = value as? [String] { map[id] = plans }
            }
            return map
        }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// The last workout, catalog and weekly stats, so the app opens on real data.
enum DiskCache {
    struct Snapshot: Codable {
        var account: String
        var session: WorkoutSession?
        var catalog: [CatalogExercise]
        var recent: [String: Int]
        var lastUsed: [String: Double]
        var weeklyTargets: [WeeklyTarget]
        var weekMuscleUsage: [MuscleUsage]
        var plannedSuggestions: [String: [SuggestedSet]]? = nil
        /// Exercise history and details, so those pages work offline. Optional: older snapshots lack them.
        var history: [String: [HistorySession]]? = nil
        var overview: [String: ExerciseOverview]? = nil
        var muscleNames: [String: String]? = nil
        var pastWorkouts: [String: WorkoutSession]? = nil
        var exerciseCacheAccess: [String: Date]? = nil
    }

    private static var url: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "fastgym-snapshot-v1.json")
    }

    static func load() -> Snapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    static func save(_ snapshot: Snapshot) {
        guard let url, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear() {
        HomeCache.clear()
        ProfileCache.clear()
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

enum TokenKeychain {
    private static var service: String { Account.environment == .test ? "space.sgym.fastgym.test" : "space.sgym.fastgym" }
    private static let account = "session"

    #if DEBUG && targetEnvironment(simulator)
    // Simulator-only test hooks and fallback; never compiled into device or release builds.
    static var simulatorDefaults = UserDefaults.standard
    static var simulatorUpdateOverride: OSStatus?
    static var simulatorAddOverride: OSStatus?
    private static var fallbackKey: String { "FastGym.simulatorSession.\(service)" }
    #endif

    struct SavedSession: Codable {
        var tokens: AuthTokens
        var isDefault: Bool
    }

    static func load() throws -> SavedSession? {
        #if DEBUG && targetEnvironment(simulator)
        if let data = simulatorDefaults.data(forKey: fallbackKey) {
            guard let saved = decode(data) else {
                throw ConvexError(message: "Unable to restore your saved session. Please sign in again.")
            }
            return saved
        }
        #endif
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let saved = decode(data) else {
            throw ConvexError(message: "Unable to restore your saved session. Please sign in again.")
        }
        return saved
    }

    static func decode(_ data: Data) -> SavedSession? {
        if let saved = try? JSONDecoder().decode(SavedSession.self, from: data) { return saved }
        guard let legacy = try? JSONDecoder().decode(AuthTokens.self, from: data) else { return nil }
        return SavedSession(tokens: legacy, isDefault: true)
    }

    static func save(_ tokens: AuthTokens, isDefault: Bool) throws {
        let data = try JSONEncoder().encode(SavedSession(tokens: tokens, isDefault: isDefault))
        let attributes = [kSecValueData as String: data]
        #if DEBUG && targetEnvironment(simulator)
        let update = simulatorUpdateOverride ?? SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        #else
        let update = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        #endif
        if update == errSecSuccess {
            clearSimulatorFallback()
            return
        }
        guard update == errSecItemNotFound else {
            if saveSimulatorFallback(data, status: update, operation: "update") { return }
            throw ConvexError(message: "Unable to securely save your session.")
        }
        var item = base
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #if DEBUG && targetEnvironment(simulator)
        let add = simulatorAddOverride ?? SecItemAdd(item as CFDictionary, nil)
        #else
        let add = SecItemAdd(item as CFDictionary, nil)
        #endif
        guard add == errSecSuccess else {
            if saveSimulatorFallback(data, status: add, operation: "add") { return }
            throw ConvexError(message: "Unable to securely save your session.")
        }
        clearSimulatorFallback()
    }

    private static func saveSimulatorFallback(_ data: Data, status: OSStatus, operation: String) -> Bool {
        NSLog("FastGym session Keychain %@ failed: OSStatus %d", operation, status)
        #if DEBUG && targetEnvironment(simulator)
        if status == errSecMissingEntitlement {
            simulatorDefaults.set(data, forKey: fallbackKey)
            return true
        }
        #endif
        return false
    }

    private static func clearSimulatorFallback() {
        #if DEBUG && targetEnvironment(simulator)
        simulatorDefaults.removeObject(forKey: fallbackKey)
        #endif
    }

    static func clear() {
        SecItemDelete(base as CFDictionary)
        clearSimulatorFallback()
    }

    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

/// Never substitute the shared account for an expired personal session.
enum AccountRecovery {
    static func canRestore(_ session: TokenKeychain.SavedSession) -> Bool { !session.isDefault }
}

private extension WorkoutSession {
    init(id: String, startedAt: Double, exercises: [SessionExercise]) {
        self.id = id; self.startedAt = startedAt; self.exercises = exercises
        status = "active"; imageUrl = nil; endedAt = nil; isOwner = true
    }
}
