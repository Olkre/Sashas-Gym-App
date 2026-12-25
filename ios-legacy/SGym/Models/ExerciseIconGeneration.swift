import Combine
import SwiftUI

struct ExerciseIconJob: Decodable, Identifiable {
    let id: String
    let exerciseId: String
    let name: String
    let status: String
    let icon: String?
    let baseIcon: String?
    let error: String?
    /// Server timestamps in milliseconds; optional so older deployments still decode.
    let createdAt: Double?
    let completedAt: Double?

    var isRunning: Bool { status == "queued" || status == "generating" }
}

/// Owned by the signed-in app, so sheet dismissal never cancels a server job.
@MainActor
final class ExerciseIconGeneration: ObservableObject {
    static let shared = ExerciseIconGeneration()
    @Published private(set) var jobs: [ExerciseIconJob] = []
    @Published private(set) var starting = Set<String>()
    @Published private(set) var completed: [String: ExerciseIconJob] = [:]
    @Published var toast = Toast(symbol: "sparkles", symbolFont: .system(size: 28),
        symbolForegroundStyle: (.blue, .purple), title: "Exercise icon ready", message: "")
    @Published var showsToast = false
    /// Average of recent successful generations, used as the "usually takes" estimate.
    @Published private(set) var averageDuration: TimeInterval?
    private var localStarts: [String: Date] = [:]
    private var delivered = Set<String>()
    private var scope: String?
    private var monitorTask: Task<Void, Never>?
    private var previousIcons: [String: Set<String>] = [:]
    private var client: ConvexClient { ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL) }

    init() { averageDuration = Self.average(Self.storedDurations) }

    /// When the running job for this exercise began, for the elapsed timer.
    func startDate(for exerciseID: String) -> Date? {
        if let created = jobs.first(where: { $0.exerciseId == exerciseID && $0.isRunning })?.createdAt {
            return Date(timeIntervalSince1970: created / 1000)
        }
        return localStarts[exerciseID]
    }

    func isRunning(_ exerciseID: String) -> Bool {
        starting.contains(exerciseID) || jobs.contains { $0.exerciseId == exerciseID && $0.isRunning }
    }

    func start(exerciseID: String, authToken: String) async throws {
        guard !isRunning(exerciseID) else { return }
        let sourceScope = scope
        starting.insert(exerciseID)
        localStarts[exerciseID] = Date()
        defer { if sourceScope == scope { starting.remove(exerciseID) } }
        struct Args: Encodable { let exerciseId: String }
        _ = try await client.mutation(path: "exerciseIcons:start", args: Args(exerciseId: exerciseID),
            authToken: authToken, as: String.self)
        guard sourceScope == scope else { return }
        await refresh(authToken: authToken)
    }

    func configure(ownerID: String) {
        let nextScope = "\(ownerID)-\(ConvexConfiguration.deploymentURL)"
        guard scope != nextScope else { return }
        reset()
        scope = nextScope
    }

    func refresh(authToken: String) async {
        let sourceScope = scope
        guard let fetched = try? await client.query(path: "exerciseIcons:list", args: ConvexEmptyArgs(),
            authToken: authToken, as: [ExerciseIconJob].self) else { return }
        guard !Task.isCancelled, sourceScope == scope else { return }
        jobs = fetched
        for job in fetched where !job.isRunning {
            guard !Task.isCancelled, sourceScope == scope else { return }
            if job.status == "succeeded", completed[job.exerciseId]?.id != job.id {
                previousIcons[job.exerciseId, default: []].insert(job.baseIcon ?? "")
                completed[job.exerciseId] = job
                recordDuration(of: job)
            }
            if !delivered.contains(job.id) {
                guard !showsToast else { continue }
                delivered.insert(job.id)
                toast = Toast(symbol: job.status == "succeeded" ? "sparkles" : "exclamationmark.circle",
                    symbolFont: .system(size: 28), symbolForegroundStyle: (.blue, .purple),
                    title: job.status == "succeeded" ? "Exercise icon ready" : "Icon generation finished",
                    message: job.status == "succeeded" ? "\(job.name) has a new icon." : (job.error ?? "Please try again."))
                showsToast = true
            }
            struct Args: Encodable { let jobId: String }
            try? await client.mutation(path: "exerciseIcons:acknowledge", args: Args(jobId: job.id),
                authToken: authToken)
        }
    }

    private static let durationsKey = "exerciseIconGeneration.durations"
    private static var storedDurations: [Double] {
        UserDefaults.standard.array(forKey: durationsKey) as? [Double] ?? []
    }

    private static func average(_ values: [Double]) -> TimeInterval? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private func recordDuration(of job: ExerciseIconJob) {
        guard let created = job.createdAt else { return }
        let finished = job.completedAt ?? Date().timeIntervalSince1970 * 1000
        let seconds = (finished - created) / 1000
        // Ignore clock-skew noise and jobs that sat unacknowledged for days.
        guard seconds > 1, seconds < 15 * 60 else { return }
        let durations = Array((Self.storedDurations + [seconds]).suffix(10))
        UserDefaults.standard.set(durations, forKey: Self.durationsKey)
        averageDuration = Self.average(durations)
    }

    func icon(for exerciseID: String?, original: String?) -> String? {
        guard let exerciseID, let job = completed[exerciseID],
              previousIcons[exerciseID]?.contains(original ?? "") == true else { return original }
        return job.icon
    }

    func clearCompleted(exerciseID: String) {
        completed[exerciseID] = nil
        previousIcons[exerciseID] = nil
    }

    func showStartError(_ message: String) {
        toast = Toast(symbol: "exclamationmark.circle", symbolFont: .system(size: 28),
            symbolForegroundStyle: (.blue, .purple), title: "Couldn’t generate icon", message: message)
        showsToast = true
    }

    func monitor(ownerID: String?, authToken: String?, isActive: Bool, refreshAuthToken: @escaping () async -> String?) {
        monitorTask?.cancel()
        monitorTask = nil
        guard let ownerID else { reset(); return }
        configure(ownerID: ownerID)
        guard authToken != nil, isActive else { return }
        monitorTask = Task {
            while !Task.isCancelled {
                guard let token = await refreshAuthToken() ?? authToken else { return }
                await refresh(authToken: token)
                do { try await Task.sleep(for: .seconds(jobs.contains(where: \.isRunning) ? 4 : 20)) }
                catch { return }
            }
        }
    }

    func reset() {
        jobs = []; completed = [:]; delivered = []; previousIcons = [:]
        starting = []; localStarts = [:]; showsToast = false; scope = nil
    }

    static func imageURL(for icon: String) -> URL? {
        guard icon.hasPrefix("generated:") else { return nil }
        var parts = URLComponents(url: ConvexConfiguration.deploymentURL, resolvingAgainstBaseURL: false)
        let host = parts?.host?.replacingOccurrences(of: ".convex.cloud", with: ".convex.site")
        parts?.host = host
        parts?.path = "/exercise-icon"
        parts?.queryItems = [URLQueryItem(name: "id", value: String(icon.dropFirst("generated:".count)))]
        return parts?.url
    }
}

struct ExerciseIconGenerationHost: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var generation = ExerciseIconGeneration.shared
    let authToken: String?
    let ownerID: String?
    let refreshAuthToken: () async -> String?

    func body(content: Content) -> some View {
        content
            .dynamicIslandToast(isPresented: $generation.showsToast, value: generation.toast)
            .onChange(of: "\(ownerID ?? "")-\(authToken ?? "")-\(scenePhase == .active)", initial: true) { _, _ in
                generation.monitor(ownerID: ownerID, authToken: authToken,
                    isActive: scenePhase == .active, refreshAuthToken: refreshAuthToken)
            }
    }
}
