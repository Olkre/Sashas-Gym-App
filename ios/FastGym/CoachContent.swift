import Foundation

// Coach data: messages, threads, tool activity and the `:::sgym-ui` cards.
// Ported from SGym's `CoachChatView` so both apps read the same stream.

struct FastCoachModel: Codable {
    struct Price: Codable {
        var input: Double
        var output: Double
    }

    var id: String
    var label: String
    var pricePerMillionUsd: Price?
}

struct CoachActivityStep: Codable, Equatable {
    enum Kind: String, Codable { case jev, tool, response }
    enum Status: String, Codable { case running, done, error }

    var id = UUID()
    var kind: Kind
    var title: String
    var detail: String?
    var status: Status = .running
    var args: String?
    var milliseconds: Int?
    var tool: String?
    var result: String?
    var selectionPending: Bool?
}

struct CoachTokenUsage: Codable, Equatable { var input: Int; var output: Int }

struct CoachChatMessage: Codable, Equatable {
    enum Role: String, Codable { case user, assistant }

    var id = UUID()
    var role: Role
    var content: String
    var activity: [CoachActivityStep] = []
    var followUps: [String] = []
    var responseDuration: TimeInterval?
    var tokenUsage: CoachTokenUsage?
    var model: String?
    /// Stopped before `done`: shown, but left out of the next request's history.
    var incomplete = false
    /// Screenshots and files sent with a user message, by name.
    var attachmentNames: [String] = []
    /// Text read from those attachments; sent to Coach but not shown in the bubble.
    var attachedText: String?

    init(role: Role, content: String) { self.role = role; self.content = content }

    /// What Coach receives: the typed message followed by any attachment text.
    var requestContent: String {
        guard let attachedText, !attachedText.isEmpty else { return content }
        return content + "\n\n" + attachedText
    }

    /// Splits a saved user message back into typed text and attachment text.
    /// The server stores them joined (see `requestContent`); web does the same
    /// (`splitAttachmentText` in web/chat/src/lib/attachments.ts).
    mutating func splitAttachmentText() {
        guard let joined = try? NSRegularExpression(pattern: "^([\\s\\S]*?)\\n\\n(--- [^\\n]+ ---\\n[\\s\\S]*)$"),
              let match = joined.firstMatch(in: content, range: NSRange(content.startIndex..., in: content)),
              let typed = Range(match.range(at: 1), in: content),
              let attached = Range(match.range(at: 2), in: content) else { return }
        let text = String(content[attached])
        let header = try? NSRegularExpression(pattern: "(?:^|\\n\\n)--- ([^\\n]+) ---\\n")
        let suffix = " (text read from the screenshot)"
        attachmentNames = (header?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []).compactMap { match in
            Range(match.range(at: 1), in: text).map { name in
                let name = String(text[name])
                return name.hasSuffix(suffix) ? String(name.dropLast(suffix.count)) : name
            }
        }
        attachedText = text
        content = String(content[typed])
    }

    private enum CodingKeys: String, CodingKey { case id, role, content, activity, followUps, responseDuration, tokenUsage, model, incomplete, attachmentNames, attachedText }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        role = try c.decode(Role.self, forKey: .role)
        content = try c.decode(String.self, forKey: .content)
        activity = (try? c.decode([CoachActivityStep].self, forKey: .activity)) ?? []
        followUps = (try? c.decode([String].self, forKey: .followUps)) ?? []
        responseDuration = try? c.decode(TimeInterval.self, forKey: .responseDuration)
        tokenUsage = try? c.decode(CoachTokenUsage.self, forKey: .tokenUsage)
        model = try? c.decode(String.self, forKey: .model)
        incomplete = (try? c.decode(Bool.self, forKey: .incomplete)) ?? false
        attachmentNames = (try? c.decode([String].self, forKey: .attachmentNames)) ?? []
        attachedText = try? c.decode(String.self, forKey: .attachedText)
    }
}

struct CoachThread: Codable, Equatable {
    var id: String
    var title: String
    var messages: [CoachChatMessage]
    var updatedAt: Date
    /// Edits made on plan cards (swaps, removed and added exercises), by plan key.
    var planStates: [String: CoachPlanState]? = nil
    /// Known to the server's shared history (the chats web shows). Nil for chats
    /// saved only on this iPhone before shared history.
    var synced: Bool? = nil
}

/// Account-scoped saved chats. Bounded so a long history never slows launch.
struct CoachThreadStore {
    static let maxThreads = 20
    static let maxMessages = 40
    let key: String?

    private struct Legacy: Decodable {
        struct Message: Decodable { var role: String; var content: String }
        var id: String
        var messages: [Message]
    }

    func load() -> [CoachThread] {
        guard let key else { return [] }
        if let data = UserDefaults.standard.data(forKey: key + ".threads"),
           let threads = try? JSONDecoder().decode([CoachThread].self, from: data) {
            return threads
        }
        // The earlier Coach saved one plain conversation; keep it as the first chat.
        guard let data = UserDefaults.standard.data(forKey: key),
              let legacy = try? JSONDecoder().decode(Legacy.self, from: data), !legacy.messages.isEmpty else { return [] }
        let messages = legacy.messages.map { CoachChatMessage(role: $0.role == "user" ? .user : .assistant, content: $0.content) }
        return [CoachThread(id: legacy.id, title: CoachThreadStore.title(for: messages), messages: messages, updatedAt: Date())]
    }

    /// Earlier keys included the auth-session suffix. Migrate only this
    /// account's exact prefix, once, so deleting a chat cannot resurrect it.
    func loadMigratingLegacySessions() -> [CoachThread] {
        guard let key else { return [] }
        let marker = key + ".accountMigrationV1"
        guard !UserDefaults.standard.bool(forKey: marker) else { return load() }
        let prefix = key + "|"
        let legacyKeys = Set(UserDefaults.standard.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(prefix) }
            .map { $0.hasSuffix(".threads") ? String($0.dropLast(".threads".count)) : $0 })
        var byID = Dictionary(load().map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.updatedAt >= b.updatedAt ? a : b })
        for legacyKey in legacyKeys {
            for thread in CoachThreadStore(key: legacyKey).load() {
                if byID[thread.id].map({ $0.updatedAt >= thread.updatedAt }) != true { byID[thread.id] = thread }
            }
        }
        save(Array(byID.values))
        UserDefaults.standard.set(true, forKey: marker)
        return load()
    }

    func save(_ threads: [CoachThread]) {
        guard let key else { return }
        let bounded = threads
            .filter { !$0.messages.isEmpty || $0.synced == true }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(Self.maxThreads)
            .map { thread -> CoachThread in
                var thread = thread
                thread.messages = Array(thread.messages.suffix(Self.maxMessages))
                return thread
            }
        if let data = try? JSONEncoder().encode(bounded) { UserDefaults.standard.set(data, forKey: key + ".threads") }
    }

    static func title(for messages: [CoachChatMessage]) -> String {
        let first = messages.first { $0.role == .user }?.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !first.isEmpty else { return "New chat" }
        return first.count > 48 ? String(first.prefix(47)) + "…" : first
    }
}

// MARK: - Shared history

/// One page of `sharedCoach:list`: the account's chats, newest first.
struct SharedCoachThreadPage: Decodable {
    struct Row: Decodable {
        var id: String
        var title: String
        var updatedAt: Double
        var running: Bool
    }
    var page: [Row]
}

/// One page of `sharedCoach:messages`, newest first, plus a running reply.
struct SharedCoachMessagePage: Decodable {
    var page: [SharedCoachMessage]
    var pending: SharedCoachMessage?
    var running: Bool
}

/// A message as the server stores it for web and iOS.
struct SharedCoachMessage: Decodable {
    struct Tool: Decodable {
        var name: String
        var status: String
        var input: String?
        var output: String?
        var error: String?
        var ms: Double?
    }
    struct Timing: Decodable { var model: String? }
    var id: String
    var role: String
    var content: String
    var tools: [Tool]?
    var followUps: [String]?
    var timing: Timing?

    /// The same message in the shape the native transcript renders and saves.
    var chatMessage: CoachChatMessage {
        var message = CoachChatMessage(role: role == "user" ? .user : .assistant, content: content)
        // iOS sends its message ID as the request ID, so a user turn keeps its identity.
        if role == "user", let id = UUID(uuidString: id) { message.id = id }
        if role == "user" { message.splitAttachmentText() }
        message.activity = (tools ?? []).map { tool in
            let name = CoachActivity.displayToolName(tool.name)
            let status: CoachActivityStep.Status = tool.status == "done" ? .done : tool.status == "error" ? .error : .running
            let title = status == .done ? "\(name) received" : status == .error ? "\(name) failed" : "Running \(name)"
            var step = CoachActivityStep(kind: .tool, title: title, detail: tool.error, status: status, args: tool.input, milliseconds: tool.ms.map { Int($0) }, tool: tool.name)
            step.result = tool.output.map { $0.count > 4_000 ? String($0.prefix(4_000)) + "…" : $0 }
            return step
        }
        message.followUps = followUps ?? []
        message.model = timing?.model
        return message
    }
}

// MARK: - Stream activity

enum CoachActivity {
    private static let muscleTools: Set<String> = [
        "sgym_bodymap", "sgym_weekly_focus", "sgym_muscle_overview",
        "sgym_get_muscle_activation", "sgym_get_exercise_muscles", "sgym_get_training_comparison",
    ]

    static func isMuscleFocused(_ prompt: String) -> Bool {
        let explicitTerms: Set<Substring> = ["muscle", "muscles", "anatomy", "activation", "bodymap"]
        if prompt.range(of: #"\b(?:body[ -]map|upper back|lower back|leg day|core workout)\b"#,
                        options: [.regularExpression, .caseInsensitive]) != nil { return true }
        return prompt.lowercased().split(whereSeparator: { !$0.isLetter }).contains { word in
            if explicitTerms.contains(word) { return true }
            // Back and core appear in many requests unrelated to anatomy.
            let group = MuscleGroup.forName(String(word))
            return group != .other && group != .core && (group != .back || word != "back")
        }
    }

    static func showsMuscleActivity(_ steps: [CoachActivityStep], parts: [CoachInlinePart]) -> Bool {
        steps.contains { step in
            step.kind == .tool && step.status != .error && step.tool.map(muscleTools.contains) == true
        } || parts.contains { part in
            switch part {
            case .card(.bodyMap), .card(.usageGraph), .card(.weeklyTargets): true
            case .placeholder(let kind): ["body-map", "muscle-usage", "usage-graph", "weekly-targets", "targets"].contains(kind)
            default: false
            }
        }
    }

    static func displayToolName(_ tool: String) -> String {
        let name = tool.replacingOccurrences(of: "sgym_", with: "").replacingOccurrences(of: "_", with: " ")
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Applies one `activity` event, mirroring SGym's `applyStreamActivity`.
    static func apply(_ event: [String: Any], to steps: inout [CoachActivityStep]) {
        guard let type = event["type"] as? String else { return }
        let tool = event["tool"] as? String
        func runningTool(_ name: String, pendingOnly: Bool = false) -> Int? {
            steps.lastIndex { $0.kind == .tool && $0.tool == name && $0.status == .running && (!pendingOnly || $0.selectionPending == true) }
        }
        switch type {
        case "jev_start":
            steps.append(CoachActivityStep(kind: .jev, title: "Picking a tool"))
        case "jev_done":
            guard let index = steps.lastIndex(where: { $0.kind == .jev && $0.status == .running }) else { return }
            let unavailable = event["unavailable"] as? Bool == true
            steps[index].status = unavailable ? .error : .done
            steps[index].tool = tool
            steps[index].title = tool.map { "Picked \(displayToolName($0))" } ?? (unavailable ? "Tool picker unavailable" : "No tool picked")
            steps[index].milliseconds = event["ms"] as? Int
        case "tool_selected":
            let name = tool ?? "training data"
            steps.append(CoachActivityStep(kind: .tool, title: "Coach selected \(displayToolName(name))", detail: "Preparing arguments", args: event["args"] as? String, tool: name, selectionPending: true))
        case "tool_arguments":
            if let tool, let index = runningTool(tool, pendingOnly: true) { steps[index].args = event["args"] as? String }
        case "tool_start":
            let name = tool ?? "Training data"
            let args = event["args"].flatMap(jsonText)
            let detail = "Selected by \(event["selectedBy"] as? String == "jev" ? "Jev" : "Coach")"
            if let index = runningTool(name, pendingOnly: true) {
                steps[index].selectionPending = false
                steps[index].title = "Running \(displayToolName(name))"
                steps[index].detail = detail
                if args != nil { steps[index].args = args }
            } else {
                steps.append(CoachActivityStep(kind: .tool, title: "Running \(displayToolName(name))", detail: detail, args: args, tool: name))
            }
        case "tool_done":
            let name = tool ?? "Training data"
            guard let index = runningTool(name) else { return }
            let error = event["error"] as? String
            steps[index].status = error == nil ? .done : .error
            steps[index].title = error == nil ? "\(displayToolName(name)) received" : "\(displayToolName(name)) failed"
            steps[index].detail = error
            steps[index].milliseconds = event["ms"] as? Int
            // Results can be large; keep enough to inspect without bloating saved chats.
            steps[index].result = (event["result"] as? String).map { $0.count > 4_000 ? String($0.prefix(4_000)) + "…" : $0 }
        case "response_start":
            steps.append(CoachActivityStep(kind: .response, title: "Writing response"))
        case "response_done":
            if let index = steps.lastIndex(where: { $0.kind == .response && $0.status == .running }) { steps[index].status = .done }
        case "failed":
            let message = event["message"] as? String ?? "Coach couldn’t respond right now."
            if let index = steps.lastIndex(where: { $0.status == .running }) {
                steps[index].status = .error
                steps[index].title = "Request failed"
                steps[index].detail = message
            } else {
                steps.append(CoachActivityStep(kind: .response, title: "Request failed", detail: message, status: .error))
            }
        default:
            break
        }
    }

    /// Running steps from a stopped or interrupted response can never finish.
    static func settle(_ steps: inout [CoachActivityStep]) {
        for index in steps.indices where steps[index].status == .running && steps[index].kind != .response {
            steps[index].status = .error
            steps[index].detail = "Interrupted"
        }
        steps.removeAll { $0.kind == .response && $0.status == .running }
    }

    private static func jsonText(_ value: Any) -> String? {
        if let text = value as? String { return text }
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - Inline cards

enum CoachInlinePart: Equatable {
    case text(String)
    case placeholder(String)
    case card(CoachCard)

    var kindKey: String {
        switch self {
        case .text: "text"
        case .placeholder: "placeholder"
        case .card(let card): "card:\(card.kind)"
        }
    }
}

/// A settings place Coach pointed to; the app writes this block itself for Ask Coach.
struct CoachOpenSettingBlock: Codable, Equatable { var id: String }

struct CoachAppSettingBlock: Codable, Equatable {
    var setting: String
    var value: String
    var muscle: String?
    var updates: [String: String]?
}

enum CoachCard: Equatable {
    case sessionOverview(CoachSessionBlock)
    case workoutPlan(CoachPlanBlock)
    case exerciseList(CoachExerciseListBlock)
    case progressChart(CoachProgressBlock)
    case usageGraph(CoachUsageBlock)
    case weeklyTargets(CoachTargetsBlock)
    case bodyMap(CoachBodyMapBlock)
    case appSetting(CoachAppSettingBlock)
    case openSetting(CoachOpenSettingBlock)
    case mermaid(String)

    var kind: String {
        switch self {
        case .sessionOverview: "session"
        case .workoutPlan: "plan"
        case .exerciseList: "exercises"
        case .progressChart: "progress"
        case .usageGraph: "usage"
        case .weeklyTargets: "targets"
        case .bodyMap: "bodymap"
        case .appSetting: "setting"
        case .openSetting: "open-setting"
        case .mermaid: "mermaid"
        }
    }
}

/// Numbers sometimes arrive as strings from the model; accept both.
private struct LooseInt: Decodable, Equatable {
    var value: Int?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let int = try? c.decode(Int.self) { value = int }
        else if let double = try? c.decode(Double.self) { value = Int(double) }
        else if let text = try? c.decode(String.self) { value = Int(text) }
    }
}

private extension KeyedDecodingContainer {
    func looseInt(_ key: Key) -> Int? { (try? decodeIfPresent(LooseInt.self, forKey: key))??.value }
    func string(_ key: Key) -> String? { try? decodeIfPresent(String.self, forKey: key) }
    func double(_ key: Key) -> Double? {
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return value }
        return string(key).flatMap(Double.init)
    }
}

struct CoachSessionBlock: Decodable, Equatable {
    struct Exercise: Decodable, Equatable {
        var name: String
        var details: String?
        var exerciseType: String?
        var icon: String?
    }
    var sessionId: String?
    var title: String
    var date: String?
    var duration: String?
    var plannedBy: String?
    var exercises: [Exercise]

    private enum Keys: String, CodingKey { case id, sessionId, title, date, duration, plannedBy, exercises }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        sessionId = c.string(.sessionId) ?? c.string(.id)
        title = CoachCardTitle.resolved(c.string(.title), fallback: "Workout")
        date = c.string(.date)
        duration = c.string(.duration)
        plannedBy = c.string(.plannedBy)
        exercises = (try? c.decode([Exercise].self, forKey: .exercises)) ?? []
    }
}

/// Title fallbacks shared with web (CARD_TITLE_DEFAULTS in web/src/features/coach/card-contract.ts).
enum CoachCardTitle {
    static func resolved(_ value: String?, fallback: String) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? fallback : trimmed
    }
}

struct CoachPlanBlock: Decodable, Equatable {
    struct Exercise: Codable, Equatable {
        struct Set: Codable, Equatable {
            var reps: Double?
            var weightLb: Double?
            var durationMinutes: Double?
            var distanceMiles: Double?
            var durationSeconds: Double?
            var notes: String?
        }
        var exerciseName: String
        var notes: String?
        var sets: [Set]
    }
    var id: String?
    var title: String
    var plannedBy: String?
    var comments: String?
    var exercises: [Exercise]

    /// Identifies this exact version of a plan, so a card Coach revised later
    /// starts fresh instead of inheriting edits made to the earlier version.
    var stateKey: String {
        (id ?? "preview:\(title)") + "|" + exercises.map { "\($0.exerciseName):\($0.sets.map(CoachSetFormat.plain).joined(separator: ","))" }.joined(separator: ";")
    }
    /// Only plans saved on the server can be kept in sync with card edits.
    var isSaved: Bool { id.map { !$0.hasPrefix("demo") && $0 != "coach" } ?? false }
}

/// A plan card as the person left it: which exercises were swapped, removed
/// or already added to the workout. Saved with the chat.
struct CoachPlanState: Codable, Equatable {
    struct Item: Codable, Equatable {
        enum Status: String, Codable { case pending, added, removed }
        var exercise: CoachPlanBlock.Exercise
        var status: Status = .pending
        /// The catalog exercise picked for this row, when it was chosen in the app.
        var exerciseId: String?
        /// The planned exercise this one replaced, kept so the swap can be undone.
        var original: CoachPlanBlock.Exercise?
    }
    var items: [Item]
    /// Rows in the plan as Coach wrote it; set changes alone also count as edits.
    var originalCount = 0
    var setsEdited = false
    var title = ""
    var planId: String?

    init(block: CoachPlanBlock) {
        items = block.exercises.map { Item(exercise: $0) }
        originalCount = items.count
        title = block.title
        planId = block.isSaved ? block.id : nil
    }

    var pending: [Int] { items.indices.filter { items[$0].status == .pending } }
    var removed: [Int] { items.indices.filter { items[$0].status == .removed } }
    var hasAdded: Bool { items.contains { $0.status == .added } }
    var isEdited: Bool { items.contains { $0.status == .removed || $0.original != nil } || setsEdited }
    /// What the plan now contains (everything not removed), for syncing and for Coach.
    var kept: [Item] { items.filter { $0.status != .removed } }

    /// The same payload as a saved plan, for `GymStore.importPlan`.
    func workoutPlan(id: String?, title: String, comments: String?, indices: [Int]) -> WorkoutPlan {
        WorkoutPlan(id: id ?? "coach", title: title, comments: comments, exercises: indices.map { index in
            let item = items[index]
            return WorkoutPlan.Exercise(exerciseName: item.exercise.exerciseName, notes: item.exercise.notes, sets: item.exercise.sets.map {
                WorkoutPlan.PlannedSet(reps: $0.reps, weightLb: $0.weightLb, durationMinutes: $0.durationMinutes, distanceMiles: $0.distanceMiles, durationSeconds: $0.durationSeconds, notes: $0.notes)
            }, exerciseId: item.exerciseId)
        })
    }

    /// One line per exercise, so Coach knows the plan as edited in the app.
    var summary: String {
        "Plan \"\(title)\"\(planId.map { " (planId \($0))" } ?? "") now contains: " + kept.map {
            "\($0.exercise.exerciseName) [\($0.exercise.sets.map(CoachSetFormat.plain).joined(separator: ", "))]\($0.status == .added ? " (added to the workout)" : "")"
        }.joined(separator: "; ")
    }
}

/// Pure plan-editing rules shared by the plan card and its tests.
enum CoachPlanEditing {
    /// Sets are logged as strength, timed holds or cardio; a swap stays within one.
    static func kind(_ exerciseType: String) -> String {
        switch exerciseType {
        case "holds": "holds"
        case "cardio", "activity": "cardio"
        default: "strength"
        }
    }

    static func kind(of sets: [CoachPlanBlock.Exercise.Set]) -> String {
        guard let first = sets.first else { return "strength" }
        if first.durationSeconds != nil { return "holds" }
        if first.durationMinutes != nil || first.distanceMiles != nil { return "cardio" }
        return "strength"
    }

    /// Exercises that train the same muscle and log the same kind of set,
    /// closest first: shared primary muscle, then what you've done recently.
    static func alternatives(
        to current: CatalogExercise?, sets: [CoachPlanBlock.Exercise.Set], excluding used: Set<String>,
        catalog: [CatalogExercise], recent: [String: Int], limit: Int = 5
    ) -> [CatalogExercise] {
        guard let current else { return [] }
        let wanted = current.exerciseType.isEmpty ? kind(of: sets) : kind(current.exerciseType)
        let primary = current.primaryMuscle.lowercased()
        let categories = Set(current.categories.map { $0.lowercased() })
        let weights = Dictionary(current.activations.map { ($0.muscleName.lowercased(), $0.percent) }, uniquingKeysWith: max)
        let scored: [(exercise: CatalogExercise, score: Double)] = catalog.compactMap { candidate in
            guard !candidate.isArchived, candidate.id != current.id, !used.contains(candidate.id), kind(candidate.exerciseType) == wanted else { return nil }
            let samePrimary = !primary.isEmpty && candidate.primaryMuscle.lowercased() == primary
            let shared = categories.intersection(candidate.categories.map { $0.lowercased() })
            guard samePrimary || !shared.isEmpty else { return nil }
            // How much of the original's muscle work the candidate also covers.
            let overlap = candidate.activations.reduce(0.0) { $0 + min($1.percent, weights[$1.muscleName.lowercased()] ?? 0) }
            let familiarity = recent[candidate.id].map { 30 * max(0.2, 1 - Double($0) * 0.05) } ?? 0
            return (candidate, (samePrimary ? 100 : 0) + Double(shared.count) * 10 + overlap * 0.3 + familiarity)
        }
        return scored.sorted { $0.score != $1.score ? $0.score > $1.score : $0.exercise.name < $1.exercise.name }.prefix(limit).map(\.exercise)
    }

    /// The same number of sets for a different exercise. Loads don't carry
    /// over between lifts, so weights are dropped until history fills them in.
    static func adapted(_ sets: [CoachPlanBlock.Exercise.Set], to exerciseType: String) -> [CoachPlanBlock.Exercise.Set] {
        let target = kind(exerciseType)
        let same = kind(of: sets) == target
        return sets.map { set in
            switch target {
            case "holds": .init(weightLb: same ? set.weightLb : nil, durationSeconds: same ? set.durationSeconds ?? 30 : 30)
            case "cardio": .init(durationMinutes: same ? set.durationMinutes ?? 10 : 10, distanceMiles: same ? set.distanceMiles : nil)
            default: .init(reps: same ? set.reps ?? 10 : 10)
            }
        }
    }

    /// Fills missing weights from the latest logged session: each planned set
    /// takes the load last used for the closest rep count (heavier on a tie).
    static func fillingWeights(_ sets: [CoachPlanBlock.Exercise.Set], from history: [HistorySession]) -> [CoachPlanBlock.Exercise.Set] {
        let logged = (history.max { $0.date < $1.date }?.sets ?? []).filter { $0.kind == "strength" && $0.weight > 0 && $0.reps > 0 }
        guard !logged.isEmpty else { return sets }
        return sets.map { set in
            guard let reps = set.reps, set.weightLb == nil else { return set }
            let best = logged.min { a, b in
                let da = abs(a.reps - reps), db = abs(b.reps - reps)
                return da != db ? da < db : a.weight > b.weight
            }
            var filled = set
            filled.weightLb = best?.weight
            return filled
        }
    }
}

/// The server sends real progress data as a `ui` event; the chat keeps it as
/// a `progress-chart` card so it is saved and redrawn with the message.
enum CoachChartEvent {
    static func block(from event: [String: Any]) -> String? {
        guard let chart = event["chart"] as? [String: Any], let payload = payload(from: chart),
              let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return "\n\n:::sgym-ui progress-chart\n\(json)\n:::"
    }

    /// A chart in the shape the card reads: one point per label. Charts saved by
    /// the server keep each session's sets; those become their heaviest working set.
    static func payload(from chart: [String: Any]) -> [String: Any]? {
        var points: [[String: Any]] = []
        if let direct = chart["points"] as? [[String: Any]], !direct.isEmpty {
            points = direct
        } else if let sessions = chart["sessions"] as? [[String: Any]] {
            // One point per workout: its heaviest working set.
            points = sessions.compactMap { session in
                let sets = (session["sets"] as? [[String: Any]] ?? []).compactMap { set -> (weight: Double, reps: Double, working: Bool)? in
                    guard let weight = (set["weightLb"] as? NSNumber)?.doubleValue, let reps = (set["reps"] as? NSNumber)?.doubleValue else { return nil }
                    return (weight, reps, set["kind"] as? String != "warmup")
                }
                let working = sets.filter(\.working)
                guard let top = (working.isEmpty ? sets : working).max(by: { $0.weight < $1.weight }), let label = session["label"] as? String else { return nil }
                let count = working.isEmpty ? sets.count : working.count
                return ["label": label, "value": top.weight, "detail": "\(Format.load(top.reps)) reps · \(count) \(count == 1 ? "set" : "sets")"]
            }
        }
        guard !points.isEmpty else { return nil }
        var payload: [String: Any] = ["points": points, "unit": chart["unit"] as? String ?? "lb"]
        if let title = chart["title"] as? String { payload["title"] = title }
        if let metric = chart["metric"] as? String { payload["metric"] = metric }
        return payload
    }
}

struct CoachExerciseListBlock: Decodable, Equatable {
    struct ProposedSet: Decodable, Equatable {
        let reps: Int
        let weightLb: Double
    }
    struct Item: Decodable, Equatable {
        var id: String?
        var name: String
        var exerciseType: String?
        var icon: String?
        var activationPercent: Double?
        var lastUsedAt: String?
        var usageInfo: String?
        var bestPerformance: String?
        /// Set on a recommendation: one sentence on why it helps.
        var why: String?
        /// A recommendation's short prescription, such as "3 × 15".
        var dose: String?

        var logSet: ProposedSet?

        private enum Keys: String, CodingKey { case logSet, id, name, exerciseType, icon, activationPercent, lastUsedAt, usageInfo, bestPerformance, why, dose }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            logSet = try? c.decode(ProposedSet.self, forKey: .logSet)
            id = c.string(.id); name = c.string(.name) ?? "Exercise"
            exerciseType = c.string(.exerciseType); icon = c.string(.icon)
            activationPercent = c.double(.activationPercent)
            lastUsedAt = c.string(.lastUsedAt); usageInfo = c.string(.usageInfo); bestPerformance = c.string(.bestPerformance)
            why = c.string(.why).flatMap { $0.isEmpty ? nil : $0 }
            // Other apps show usageInfo, so the coach puts a recommendation's dose there.
            dose = (c.string(.dose) ?? (why == nil ? nil : usageInfo)).flatMap { $0.isEmpty ? nil : $0 }
        }
    }
    var title: String
    var items: [Item]

    /// Recommended exercises with reasons, drawn as suggestion rows rather than library rows.
    var isSuggestions: Bool { items.contains { $0.why != nil } }
}

struct CoachProgressBlock: Decodable, Equatable {
    struct Point: Decodable, Equatable { var label: String; var value: Double; var detail: String? }
    var title: String
    var metric: String
    var unit: String?
    var points: [Point]
}

struct CoachUsageBlock: Decodable, Equatable {
    struct Item: Equatable { var name: String; var sets: Int }
    var title: String
    var period: String?
    var items: [Item]

    private enum Keys: String, CodingKey { case title, period, items, muscles }
    /// Coach sometimes copies field names straight from the tool it read
    /// (sgym_muscle_overview returns directSets/weightedSets), so accept those too.
    private struct Raw: Decodable {
        var name: String
        var sets: Double?
        var directSets: Double?
        var currentSets: Double?
        var weightedSets: Double?
        var activationWeightedSets: Double?
        var count: Double { sets ?? directSets ?? currentSets ?? weightedSets ?? activationWeightedSets ?? 0 }
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        title = c.string(.title) ?? "Muscle usage"
        period = c.string(.period)
        let raw = (try? c.decode([Raw].self, forKey: .items)) ?? (try? c.decode([Raw].self, forKey: .muscles)) ?? []
        items = raw.map { Item(name: $0.name, sets: Int($0.count.rounded())) }
    }
}

struct CoachTargetsBlock: Decodable, Equatable {
    struct Item: Decodable, Equatable {
        var name: String
        var currentSets: Int
        var targetSets: Int
        var lastTrainedAt: Double?
    }
    var title: String
    var period: String?
    var items: [Item]
}

struct CoachBodyMapBlock: Decodable, Equatable {
    struct Muscle: Decodable, Equatable { var name: String; var activation: Double? }
    var title: String
    var muscles: [Muscle]
    var note: String?
}

enum CoachInlineContent {
    private static let marker = ":::sgym-ui"

    /// Splits a response into prose and cards. While streaming, an unfinished
    /// card becomes a placeholder and a half-received marker is held back.
    static func parse(_ content: String, isStreaming: Bool) -> [CoachInlinePart] {
        var parts: [CoachInlinePart] = []
        var rest = Substring(content)
        func appendText(_ text: Substring) {
            var remaining = text
            while let fenceStart = remaining.range(of: "```mermaid") {
                let before = remaining[..<fenceStart.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if !before.isEmpty { parts.append(.text(before)) }
                var body = remaining[fenceStart.upperBound...]
                if let newline = body.firstIndex(of: "\n") {
                    body = body[body.index(after: newline)...]
                }
                guard let fenceEnd = body.range(of: "```") else {
                    if isStreaming { parts.append(.placeholder("diagram")) }
                    else {
                        let fallback = remaining[fenceStart.lowerBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                        if !fallback.isEmpty { parts.append(.text(fallback)) }
                    }
                    return
                }
                let source = body[..<fenceEnd.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if !source.isEmpty { parts.append(.card(.mermaid(source))) }
                remaining = body[fenceEnd.upperBound...]
            }
            let trimmed = remaining.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { parts.append(.text(trimmed)) }
        }
        while let range = rest.range(of: marker) {
            appendText(rest[..<range.lowerBound])
            rest = rest[range.upperBound...]
            guard let jsonStart = rest.firstIndex(of: "{") else {
                if isStreaming { parts.append(.placeholder(rest.trimmingCharacters(in: .whitespacesAndNewlines))) }
                return parts
            }
            let type = rest[..<jsonStart]
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let jsonEnd = matchingBrace(in: rest, from: jsonStart) else {
                if isStreaming { parts.append(.placeholder(type)) }
                return parts
            }
            let json = rest[jsonStart...jsonEnd]
            var after = rest[rest.index(after: jsonEnd)...].drop { $0.isWhitespace }
            if after.hasPrefix("```") { after = after.dropFirst(3).drop { $0.isWhitespace } }
            if after.hasPrefix(":::"), !after.hasPrefix(marker) { after = after.dropFirst(3) }
            else if isStreaming, !after.isEmpty, ":::".hasPrefix(after) || "```".hasPrefix(after) { after = "" }
            rest = after
            if let card = decode(type: type, json: String(json)) { parts.append(.card(card)) }
            // A finished card this build can't draw: a newer build may.
            else if !isStreaming { AppUpdate.unsupportedContentSeen() }
        }
        if isStreaming {
            for length in stride(from: min(marker.count - 1, rest.count), through: 1, by: -1) where rest.hasSuffix(marker.prefix(length)) {
                rest = rest.dropLast(length)
                break
            }
        }
        appendText(rest)
        return parts
    }

    /// Plain text for copying: cards become a short readable summary.
    static func plainText(_ content: String) -> String {
        parse(content, isStreaming: false).map { part -> String in
            switch part {
            case .text(let text): return text
            case .placeholder: return ""
            case .card(let card): return summary(card)
            }
        }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    static func summary(_ card: CoachCard) -> String {
        switch card {
        case .sessionOverview(let block):
            return ([block.title] + block.exercises.map { "\($0.name)\($0.details.map { ": \($0)" } ?? "")" }).joined(separator: "\n")
        case .workoutPlan(let block):
            return ([block.title] + block.exercises.map { exercise in
                "\(exercise.exerciseName): " + exercise.sets.map(CoachSetFormat.plain).joined(separator: ", ")
            }).joined(separator: "\n")
        case .exerciseList(let block): return block.items.map(\.name).joined(separator: "\n")
        case .progressChart(let block): return ([block.title ?? "Progress"] + block.points.map { "\($0.label): \(Format.load($0.value))\(block.unit.map { " \($0)" } ?? "")" }).joined(separator: "\n")
        case .usageGraph(let block): return ([block.title] + block.items.map { "\($0.name): \($0.sets) sets" }).joined(separator: "\n")
        case .weeklyTargets(let block): return ([block.title ?? "Weekly targets"] + block.items.map { "\($0.name): \($0.currentSets)/\($0.targetSets)" }).joined(separator: "\n")
        case .bodyMap(let block): return block.muscles.map(\.name).joined(separator: ", ")
        case .appSetting(let block): return "\(block.setting): \(block.value)"
        case .openSetting(let block): return block.id
        case .mermaid(let source): return source
        }
    }

    private static func matchingBrace(in text: Substring, from start: Substring.Index) -> Substring.Index? {
        var depth = 0, inString = false, escaping = false
        var index = start
        while index < text.endIndex {
            let char = text[index]
            if inString {
                if escaping { escaping = false } else if char == "\\" { escaping = true } else if char == "\"" { inString = false }
            } else if char == "\"" {
                inString = true
            } else if char == "{" {
                depth += 1
            } else if char == "}" {
                depth -= 1
                if depth == 0 { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func decode(type: String, json: String) -> CoachCard? {
        let data = Data(json.utf8)
        let decoder = JSONDecoder()
        switch type.lowercased().replacingOccurrences(of: "_", with: "-") {
        case "session-overview", "session-summary", "session", "workout-overview", "workout-summary", "workout":
            return (try? decoder.decode(CoachSessionBlock.self, from: data)).map(CoachCard.sessionOverview)
        case "workout-plan", "planned-workout":
            return (try? decoder.decode(CoachPlanBlock.self, from: data)).map(CoachCard.workoutPlan)
        case "exercise-list", "exercises":
            return (try? decoder.decode(CoachExerciseListBlock.self, from: data)).map(CoachCard.exerciseList)
        case "progress-chart":
            if let block = try? decoder.decode(CoachProgressBlock.self, from: data) { return .progressChart(block) }
            guard let chart = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let payload = CoachChartEvent.payload(from: chart),
                  let normalized = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
            return (try? decoder.decode(CoachProgressBlock.self, from: normalized)).map(CoachCard.progressChart)
        case "muscle-usage", "usage-graph":
            return (try? decoder.decode(CoachUsageBlock.self, from: data)).map(CoachCard.usageGraph)
        case "weekly-targets", "targets":
            return (try? decoder.decode(CoachTargetsBlock.self, from: data)).map(CoachCard.weeklyTargets)
        case "body-map":
            return (try? decoder.decode(CoachBodyMapBlock.self, from: data)).map(CoachCard.bodyMap)
        case "app-setting", "setting":
            return (try? decoder.decode(CoachAppSettingBlock.self, from: data)).map(CoachCard.appSetting)
        case "open-setting":
            return (try? decoder.decode(CoachOpenSettingBlock.self, from: data)).map(CoachCard.openSetting)
        default:
            return nil
        }
    }
}

extension CoachPlanBlock {
    private enum Keys: String, CodingKey { case id, title, plannedBy, comments, exercises }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = c.string(.id)
        title = CoachCardTitle.resolved(c.string(.title), fallback: "Workout plan")
        plannedBy = c.string(.plannedBy)
        comments = c.string(.comments)
        exercises = try c.decode([Exercise].self, forKey: .exercises)
    }
}

extension CoachExerciseListBlock {
    private enum Keys: String, CodingKey { case title, items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        title = CoachCardTitle.resolved(c.string(.title), fallback: "Exercises")
        items = try c.decode([Item].self, forKey: .items)
    }
}

extension CoachProgressBlock {
    private enum Keys: String, CodingKey { case title, metric, unit, points }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        title = CoachCardTitle.resolved(c.string(.title), fallback: "Progress")
        metric = CoachCardTitle.resolved(c.string(.metric), fallback: title)
        unit = c.string(.unit)
        points = try c.decode([Point].self, forKey: .points)
    }
}

extension CoachTargetsBlock {
    private enum Keys: String, CodingKey { case title, period, items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        title = CoachCardTitle.resolved(c.string(.title), fallback: "Weekly targets")
        period = c.string(.period)
        items = try c.decode([Item].self, forKey: .items)
    }
}

extension CoachBodyMapBlock {
    private enum Keys: String, CodingKey { case title, muscles, note }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        title = CoachCardTitle.resolved(c.string(.title), fallback: "Muscle map")
        muscles = try c.decode([Muscle].self, forKey: .muscles)
        note = c.string(.note)
    }
}

enum CoachSetFormat {
    static func plain(_ set: CoachPlanBlock.Exercise.Set) -> String {
        var parts: [String] = []
        if let reps = set.reps, let weight = set.weightLb { parts.append("\(Format.load(reps))@\(Format.load(weight))lb") }
        else if let reps = set.reps { parts.append("\(Format.load(reps)) reps") }
        else if let weight = set.weightLb { parts.append("\(Format.load(weight)) lb") }
        if let minutes = set.durationMinutes { parts.append("\(Format.load(minutes)) min") }
        if let miles = set.distanceMiles { parts.append("\(Format.load(miles)) mi") }
        if let seconds = set.durationSeconds { parts.append("\(Format.load(seconds)) sec") }
        return parts.isEmpty ? "Planned set" : parts.joined(separator: " · ")
    }

    /// Older Coach cards and recommendations store English set strings. Decode
    /// the known forms on the way to the shared renderer and keep other text as written.
    static func summary(_ details: String) -> SetSummary {
        let sections = details.replacingOccurrences(of: "􀫸", with: "✦").components(separatedBy: "✦")
        let entries = sections.enumerated().flatMap { index, section in
            var entries = section.split { $0 == "," || $0 == "\n" || $0 == ";" }.map { value -> SetSummary.Entry in
                let token = value.trimmingCharacters(in: .whitespacesAndNewlines)
                let pieces = token.split(maxSplits: 1, whereSeparator: { $0 == "×" || $0 == "x" }).map {
                    $0.trimmingCharacters(in: .whitespaces)
                }
                if pieces.count == 2, let count = Int(pieces[0]), count > 0, count <= 100,
                   (token.contains("×") || count < 10 || pieces[1].contains("@")),
                   let set = summarySet(pieces[1]) {
                    return SetSummary.entry(set, count: count)
                }
                if let set = summarySet(token) { return SetSummary.entry(set, count: 1) }
                return .init(runs: [.init(text: token)], spoken: token)
            }.filter { !$0.text.isEmpty }
            if index > 0, !entries.isEmpty {
                entries[0].runs.insert(.init(text: "✦\u{00A0}"), at: 0)
                entries[0].spoken = AppLanguage.text("Plan targets") + ": " + entries[0].spoken
            }
            return entries
        }
        return SetSummary(entries: entries)
    }

    private static func summarySet(_ token: String) -> SetSummary.Set? {
        if let parsed = parseToken(token), let reps = Double(parsed.reps), let weight = Double(parsed.weight) {
            let pounds = token.localizedCaseInsensitiveContains("kg") ? WeightUnit.kilograms.pounds(fromDisplayed: weight) : weight
            return .init(reps: reps, weightLb: pounds)
        }
        let value = token.lowercased()
        for (suffix, key) in [
            ("reps", \SetSummary.Set.reps), ("rep", \.reps), ("(bodyweight)", \.reps),
            ("minutes", \.minutes), ("min", \.minutes), ("m", \.minutes),
            ("seconds", \.seconds), ("sec", \.seconds), ("s", \.seconds),
            ("mi", \.miles), ("lbs", \.weightLb), ("lb", \.weightLb),
        ] where value.hasSuffix(suffix) {
            guard let amount = Double(value.dropLast(suffix.count).trimmingCharacters(in: .whitespaces)) else { continue }
            var set = SetSummary.Set()
            set[keyPath: key] = amount
            return set
        }
        if value.hasSuffix("kg"), let amount = Double(value.dropLast(2).trimmingCharacters(in: .whitespaces)) {
            return .init(weightLb: WeightUnit.kilograms.pounds(fromDisplayed: amount))
        }
        if let reps = Double(value) { return .init(reps: reps) }
        let clock = value.split(separator: ":").compactMap { Double($0) }
        if clock.count == 2, value.filter({ $0 == ":" }).count == 1 {
            return .init(seconds: clock[0] * 60 + clock[1])
        }
        return nil
    }

    /// "8@135lb" → ("8", "135"); also accepts "135 x 8" and "8 reps @ 135 lbs".
    static func parseToken(_ token: String) -> (reps: String, weight: String)? {
        let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
        func strip(_ value: String, _ suffixes: [String]) -> String {
            var value = value.trimmingCharacters(in: .whitespaces)
            for suffix in suffixes where value.lowercased().hasSuffix(suffix) {
                value = String(value.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
            return value
        }
        let at = cleaned.components(separatedBy: "@")
        if at.count == 2 {
            let reps = strip(at[0], ["reps", "rep"]), weight = strip(at[1], ["lbs", "lb", "kg"])
            if !reps.isEmpty, !weight.isEmpty { return (reps, weight) }
        }
        for separator in ["×", "x", "X", "*"] {
            let parts = cleaned.components(separatedBy: separator)
            guard parts.count == 2 else { continue }
            let first = strip(parts[0], ["lbs", "lb", "kg"]), second = strip(parts[1], ["lbs", "lb", "kg", "reps"])
            guard let a = Double(first), let b = Double(second) else { continue }
            // The smaller number is almost always the reps.
            return a > b && b <= 50 ? (Format.load(b), Format.load(a)) : (Format.load(a), Format.load(b))
        }
        return nil
    }
}
