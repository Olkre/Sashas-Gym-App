import UIKit

/// One explicit Coach request at a time. Typing and catalog filtering never call AI.
enum WorkoutCoachSearch {
    static func isQuestion(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard let first = words.first else { return false }
        return text.count > 44 || words.count > 6 || text.contains("?") || words.starts(with: ["based", "on"]) || ["what", "how", "why", "should", "can", "could", "which", "recommend", "suggest", "plan", "сплануй", "help", "log", "record", "add", "запиши", "додай", "що", "як", "чи", "порадь"].contains(first)
    }

    /// A session time correction opens a reviewable native editor. Relative
    /// times are resolved on submission so "20 minutes ago" stays accurate.
    static func editsStartTime(_ text: String) -> Bool {
        let value = text.lowercased()
        return ["start time", "started at", "started my workout", "started my session", "started training", "started the workout", "started the session", "початок тренування"].contains(where: value.contains)
            && !["when", "what time", "коли"].contains(where: value.hasPrefix)
    }

    static func proposedStart(_ text: String, current: Date, now: Date = Date()) -> Date {
        let value = text.lowercased()
        if let match = value.firstMatch(of: /([0-9]{1,3})\s*(min(?:ute)?s?|hours?|hrs?)\s+ago/) {
            let seconds = (Double(match.1) ?? 0) * (match.2.hasPrefix("m") ? 60 : 3600)
            return now.addingTimeInterval(-seconds)
        }
        if let match = value.firstMatch(of: /(?:at|to)\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b/),
           var hour = Int(match.1), let minute = Int(match.2 ?? "0"), minute < 60 {
            if let period = match.3 {
                guard (1...12).contains(hour) else { return current }
                hour = hour % 12 + (period == "pm" ? 12 : 0)
            } else if match.2 == nil { return current }
            guard hour < 24 else { return current }
            return Calendar.current.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute), matchingPolicy: .nextTime, direction: .backward) ?? current
        }
        return current
    }

    static func context(_ session: WorkoutSession?) -> String {
        guard let session else { return "No workout is in progress." }
        var lines = ["Current live workout (including local changes), started at \(Date(timeIntervalSince1970: session.startedAt / 1000).ISO8601Format()):"]
        for exercise in session.exercises.sorted(by: { $0.order < $1.order }) {
            let sets = exercise.loggedSets.map { set in
                let m = set.metrics
                switch m.kind {
                case "holds":
                    let load = m.weightLb > 0 ? ", \(Format.load(m.weightLb)) lb added" : ""
                    return "\(Format.load(m.durationSeconds)) seconds\(load)"
                case "cardio", "activity": return "\(Format.load(m.durationMinutes)) minutes, \(Format.load(m.distanceMiles)) miles"
                default: return "\(Format.load(m.reps)) reps at \(Format.load(m.weightLb)) lb"
                }
            }
            lines.append("- \(exercise.name): \(sets.isEmpty ? "no sets logged yet (unperformed)" : sets.joined(separator: ", "))")
        }
        return String(lines.joined(separator: "\n").prefix(12_000))
    }

    /// Coach may return a Markdown table instead of an exercise-list block.
    /// Keep row order and use the first cell as the exact catalog name.
    static func tableRows(in prose: String) -> [[String]] {
        let lines = prose.components(separatedBy: .newlines)
        var rows: [[String]] = []
        var columnCount: Int?
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("|"), trimmed.hasSuffix("|") else {
                columnCount = nil
                continue
            }
            let cells = trimmed.dropFirst().dropLast().split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            let isSeparator = cells.count > 1 && cells.allSatisfy { cell in
                cell.contains("-") && cell.allSatisfy { $0 == "-" || $0 == ":" }
            }
            if isSeparator, index > 0, lines[index - 1].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                let heading = lines[index - 1].split(separator: "|").first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
                columnCount = heading.contains("exercise") || heading.contains("вправа") ? cells.count : nil
            } else if cells.count == columnCount, cells.first?.isEmpty == false {
                rows.append(cells)
            }
        }
        return rows
    }

    private static func tableExercise(_ name: String, catalog: [CatalogExercise]) -> CatalogExercise? {
        let name = name.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        let matches = catalog.filter {
            !$0.isArchived && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        return matches.count == 1 ? matches.first : nil
    }

    static func prose(_ content: String, streaming: Bool, catalog: [CatalogExercise]) -> String {
        let rendered = streaming ? Set<String>() : Set(recommendations(content, catalog: catalog).map(\.id))
        return CoachInlineContent.parse(content, isStreaming: streaming).compactMap { part -> String? in
            guard case .text(let text) = part else { return nil }
            let rows = tableRows(in: text)
            var lines = text.components(separatedBy: .newlines)
            let bullets = rows.compactMap { row -> String? in
                if let exercise = tableExercise(row[0], catalog: catalog), rendered.contains(exercise.id) { return nil }
                return "• " + row.joined(separator: " · ")
            }
            if let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("|") }) {
                if streaming { lines.removeSubrange(start...) }
                else if !rows.isEmpty {
                    lines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("|") }
                    lines.insert(contentsOf: bullets, at: start)
                }
            }
            return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    static func tableDose(for exercise: CatalogExercise, in content: String) -> String? {
        guard let row = tableRows(in: content).first(where: { tableExercise($0[0], catalog: [exercise]) != nil }),
              row.count >= 3 else { return nil }
        let sets = row[1].trimmingCharacters(in: CharacterSet(charactersIn: " ×x"))
        return sets.isEmpty || row[2].isEmpty ? nil : "\(sets) × \(row[2])"
    }

    static func prescription(for exercise: CatalogExercise, in content: String) -> String? {
        for case .card(.exerciseList(let block)) in CoachInlineContent.parse(content, isStreaming: false) {
            if let usage = block.items.first(where: { $0.id == exercise.id })?.usageInfo {
                let text = usage.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
        }
        return tableDose(for: exercise, in: content)
    }

    private static func exerciseListNames(in prose: String) -> [String] {
        prose.components(separatedBy: .newlines).compactMap { line in
            // A named bullet with a set/rep prescription is an actionable
            // recommendation. Ignore incidental references in paragraphs.
            guard let item = line.firstMatch(of: /^\s*(?:[-*+•]|[0-9]+[.)])\s+([^:]+):\s*(.*)$/),
                  item.2.range(of: #"\b[0-9]+\s*(?:sets?|[×x])"#, options: .regularExpression) != nil
            else { return nil }
            return String(item.1).trimmingCharacters(in: .whitespaces)
        }
    }

    static func recommendations(_ content: String, catalog: [CatalogExercise]) -> [CatalogExercise] {
        var ids = Set<String>()
        let parts = CoachInlineContent.parse(content, isStreaming: false)
        let structured = parts.flatMap { part -> [CatalogExercise] in
            if case .card(.workoutPlan(let plan)) = part {
                return plan.exercises.compactMap { item in
                    guard let entry = tableExercise(item.exerciseName, catalog: catalog), ids.insert(entry.id).inserted else { return nil }
                    return entry
                }
            }
            guard case .card(.exerciseList(let block)) = part else { return [] }
            return block.items.compactMap { item in
                // Resolve only real, active catalog entries; never create from model text.
                let match = item.id == nil
                    ? tableExercise(item.name, catalog: catalog)
                    : catalog.first { $0.id == item.id && !$0.isArchived }
                guard let match, ids.insert(match.id).inserted else { return nil }
                return match
            }
        }
        if !structured.isEmpty { return Array(structured.prefix(3)) }
        let table = parts.flatMap { part -> [CatalogExercise] in
            guard case .text(let text) = part else { return [] }
            let names = tableRows(in: text).map { $0[0] } + exerciseListNames(in: text)
            return names.compactMap { name in
                guard let entry = tableExercise(name, catalog: catalog), ids.insert(entry.id).inserted else { return nil }
                return entry
            }
        }
        if !table.isEmpty { return Array(table.prefix(3)) }

        // Older servers can reply with prose only. Look for explicit
        // recommendation sentences, never generic mentions in the explanation.
        let sentences = parts.compactMap { part -> String? in
            if case .text(let prose) = part { return prose }
            return nil
        }.joined(separator: "\n").components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
        return sentences.compactMap { sentence -> CatalogExercise? in
            let opening = sentence.replacingOccurrences(of: "**", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let lead = opening.range(
                of: #"^(start with|finish with|try|i recommend|i'd start with|i’d start with)\s+(?:the\s+)?"#,
                options: [.regularExpression, .caseInsensitive]
            ) else { return nil }
            let recommendation = String(opening[lead.upperBound...])
            let matches = catalog.filter { exercise in
                guard !exercise.isArchived else { return false }
                // Some replies pluralize catalog labels, e.g. "Try T-bar rows".
                return [exercise.name, exercise.name + "s"].contains { name in
                    guard let match = recommendation.range(of: name, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) else { return false }
                    return match.upperBound == recommendation.endIndex
                        || ",;:".contains(recommendation[match.upperBound])
                        || recommendation[match.upperBound...].lowercased().hasPrefix(" for ")
                }
            }
            guard matches.count == 1, let exercise = matches.first, ids.insert(exercise.id).inserted else { return nil }
            return exercise
        }.prefix(3).map { $0 }
    }

    static func libraryOptions(for question: String, reply: String, catalog: [CatalogExercise], recent: [String: Int]) -> [CatalogExercise] {
        let query = question.lowercased()
        guard query.contains("train") || query.contains("exercise") || query.contains("workout") else { return [] }
        let words = query.split { !$0.isLetter }.joined(separator: " ")
        let matchingGroups = MuscleGroup.allCases.filter { group in
            group != .other && (" " + words + " ").contains(" " + group.rawValue.lowercased() + " ")
        }
        guard matchingGroups.count == 1, let group = matchingGroups.first else { return [] }
        let candidates = catalog.filter { !$0.isArchived && MuscleGroup.of($0) == group }
        let explicitlyRecommendsRows = group == .back && reply.localizedCaseInsensitiveContains("prioritize horizontal rows")
        let rows = explicitlyRecommendsRows
            ? candidates.filter { $0.name.localizedCaseInsensitiveContains("row") }
            : []
        let ranked = ExerciseSearch.rank(rows.isEmpty ? candidates : rows, query: ExerciseQuery(recent: recent))
        return Array(ranked.prefix(3))
    }

    static func workoutPlan(in content: String) -> CoachPlanBlock? {
        CoachInlineContent.parse(content, isStreaming: false).compactMap { part -> CoachPlanBlock? in
            guard case .card(.workoutPlan(let block)) = part, !block.exercises.isEmpty else { return nil }
            return block
        }.first
    }

    static func proposedSet(in content: String, exerciseID: String) -> CoachExerciseListBlock.ProposedSet? {
        let items = CoachInlineContent.parse(content, isStreaming: false).flatMap { part -> [CoachExerciseListBlock.Item] in
            guard case .card(.exerciseList(let block)) = part else { return [] }
            return block.items
        }
        guard items.count == 1, let item = items.first, item.id == exerciseID,
              let set = item.logSet, (1...999).contains(set.reps),
              set.weightLb.isFinite, (0...5000).contains(set.weightLb) else { return nil }
        return set
    }

    static let pickerFormat = """
        Workout picker format: keep advice brief. For a full workout request, return a :::sgym-ui workout-plan block with title and exercises, each with an exact catalog exerciseName and a sets array containing one object per set (reps with optional weightLb, or durationSeconds for holds, or durationMinutes for cardio). Close the block with :::. The preview can be added by the user. For individual recommendations, return up to three exact SGym catalog names in an exercise-list card with catalog IDs. Use one short explanation. Avoid Markdown tables. If a card is unavailable, use individual bullets in the form “Exercise name: 2 sets of 8–12” with the appropriate prescription.
        """

    /// `format` is appended to the question; `context` replaces the live-workout context.
    @MainActor static func stream(store: GymStore, question: String, history: [CoachChatMessage], format: String = pickerFormat,
                                  context overrideContext: String? = nil, onText: (String) -> Void) async throws -> [String] {
        try AISettings.requireEnabled()
        let models: [FastCoachModel] = try await store.featureQuery("coachModels:listAllowed")
        let preferred = UserDefaults.standard.string(forKey: "FastGym.coach.model")
        guard let model = models.first(where: { $0.id == preferred }) ?? models.first else {
            throw ConvexError(message: "No Coach models are enabled.")
        }
        let context = overrideContext ?? context(store.session)
        var token = try await store.coachToken()
        for attempt in 0...1 {
            try Task.checkCancellation()
            var endpoint = URLComponents(url: store.deployment, resolvingAgainstBaseURL: false)!
            endpoint.host = endpoint.host?.replacingOccurrences(of: ".convex.cloud", with: ".convex.site")
            try AISettings.requireEnabled()
            endpoint.path = "/coach/stream"
            var request = URLRequest(url: endpoint.url!)
            request.httpMethod = "POST"
            request.timeoutInterval = 180
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "message": question + "\n\n" + format,
                "model": model.id, "mode": "workoutSearch",
                "history": history.suffix(6).map { ["role": $0.role.rawValue, "content": $0.content] },
                "context": context, "timeZone": TimeZone.autoupdatingCurrent.identifier,
            ])
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            if attempt == 0, status == 401 || status == 403 {
                token = try await store.refreshCoachToken()
                continue
            }
            guard (200..<300).contains(status) else {
                var body = Data()
                for try await byte in bytes { if body.count < 16_000 { body.append(byte) } }
                let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
                throw ConvexError(message: json?["error"] as? String ?? "Coach couldn’t connect. Try again.")
            }
            var parser = CoachEventStreamParser()
            func consume(_ event: CoachEventStreamParser.Event) throws -> [String]? {
                guard let data = event.data.data(using: .utf8), let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
                switch event.name {
                case "chunk": if let text = json["content"] as? String { onText(text) }
                case "error": throw ConvexError(message: json["message"] as? String ?? "Coach couldn’t respond.")
                case "done": return json["followUps"] as? [String] ?? []
                default: break
                }
                return nil
            }
            for try await byte in bytes {
                try Task.checkCancellation()
                if let event = parser.append(byte), let followUps = try consume(event) { return followUps }
            }
            if let event = parser.finish(), let followUps = try consume(event) { return followUps }
            throw ConvexError(message: "The answer was interrupted. Try again.")
        }
        throw ConvexError(message: "Please sign in again to use Coach.")
    }
}

@MainActor
final class WorkoutCoachSearchView: UIView {
    typealias Responder = @MainActor (String, [CoachChatMessage], @escaping (String) -> Void) async throws -> [String]
    private let store: GymStore
    private let respond: Responder
    private let stack = UIStackView()
    private let ask = UIButton(type: .system)
    private let answer = CoachMarkdownView()
    private let status = UILabel()
    private let exercises = UIStackView()
    private let actions = UIStackView()
    private let suggestions = CoachSuggestionStrip()
    private let heading = UIStackView()
    private let identity = UILabel()
    private let stop = UIButton(type: .system)
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var query = ""
    private var lastQuestion: String?
    private var content = ""
    private var history: [CoachChatMessage] = []
    private var lastRender = Date.distantPast
    var onHeightChange: (() -> Void)?
    var onOpenExercise: ((CatalogExercise) -> Void)?
    var onEditStart: ((Date) -> Void)?
    var onContinue: (([CoachChatMessage]) -> Void)?
    var onSubmit: ((String) -> Void)?

    init(store: GymStore, responder: Responder? = nil) {
        self.store = store
        self.respond = responder ?? { question, history, onText in
            try await WorkoutCoachSearch.stream(store: store, question: question, history: history, onText: onText)
        }
        super.init(frame: .zero)
        backgroundColor = Theme.surface
        layer.cornerCurve = .continuous
        layer.cornerRadius = 24
        stack.axis = .vertical
        stack.spacing = 12
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = .init(top: 8, leading: 12, bottom: 8, trailing: 12)
        pin(stack)
        ask.contentHorizontalAlignment = .leading
        ask.accessibilityIdentifier = "workoutSearch.askCoach"
        ask.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.submit(self.lastQuestion)
        }, for: .primaryActionTriggered)
        answer.accessibilityIdentifier = "workoutSearch.answer"
        status.font = .preferredFont(forTextStyle: .subheadline)
        status.adjustsFontForContentSizeCategory = true
        status.textColor = .secondaryLabel
        status.numberOfLines = 0
        exercises.axis = .vertical
        exercises.spacing = 8
        actions.axis = .vertical
        actions.spacing = 8
        var stopConfig = Self.glassButton()
        stopConfig.image = UIImage(systemName: "stop.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        stopConfig.baseForegroundColor = .secondaryLabel
        stop.configuration = stopConfig
        stop.heightAnchor.constraint(equalToConstant: 34).isActive = true
        stop.accessibilityLabel = AppLanguage.text("Stop")
        stop.widthAnchor.constraint(equalToConstant: 34).isActive = true
        stop.isHidden = true
        stop.addAction(UIAction { [weak self] _ in self?.cancel() }, for: .primaryActionTriggered)
        heading.alignment = .center
        identity.font = .preferredFont(forTextStyle: .headline)
        identity.adjustsFontForContentSizeCategory = true
        identity.text = AppLanguage.text("Coach")
        identity.textColor = .label
        heading.addArrangedSubview(ask)
        heading.addArrangedSubview(identity)
        heading.addArrangedSubview(stop)
        let askHeight = ask.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        askHeight.priority = .defaultHigh
        askHeight.isActive = true
        suggestions.onSelect = { [weak self] prompt in self?.submit(prompt) }
        suggestions.clipsToBounds = true
        [heading, status, exercises, answer, actions, suggestions].forEach(stack.addArrangedSubview)
        reset()
    }
    required init?(coder: NSCoder) { nil }
    isolated deinit { task?.cancel() }

    private static func glassButton() -> UIButton.Configuration {
        if #available(iOS 26.0, *) { return .glass() }
        var config = UIButton.Configuration.gray()
        config.cornerStyle = .capsule
        return config
    }

    func update(query: String) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != self.query else { return }
        self.query = text
        reset()
        if WorkoutCoachSearch.editsStartTime(text) {
            ask.configuration?.title = AppLanguage.text("Edit start time")
            ask.configuration?.image = UIImage(systemName: "clock.arrow.circlepath")
        }
    }

    func cancel() {
        guard task != nil else { return }
        generation = UUID()
        task?.cancel()
        task = nil
        stop.isHidden = true
        showAskButton()
        content = ""
        answer.isHidden = true
        status.text = AppLanguage.text("Coach stopped. Tap Ask Coach to try again.")
        status.isHidden = false
        onHeightChange?()
    }

    private func reset() {
        cancel()
        generation = UUID()
        backgroundColor = .clear
        stack.directionalLayoutMargins = .zero
        content = ""
        history = []
        lastQuestion = nil
        answer.setMarkdown("")
        answer.isHidden = true
        status.isHidden = true
        clearActions()
        showAskButton()
        stop.isHidden = true
        onHeightChange?()
    }

    private func showAskButton() {
        var config = Self.glassButton()
        config.title = AppLanguage.text("Ask Coach")
        config.image = UIImage(systemName: "sparkles")
        config.baseForegroundColor = .label
        config.imagePadding = 10
        config.contentInsets = .init(top: 10, leading: 18, bottom: 10, trailing: 18)
        config.titleLineBreakMode = .byWordWrapping
        ask.configuration = config
        ask.isHidden = false
        identity.isHidden = true
    }

    /// True while only the Ask Coach button shows: nothing asked, streaming or answered yet.
    var isIdle: Bool { task == nil && !ask.isHidden && answer.isHidden && status.isHidden }

    func height(for width: CGFloat) -> CGFloat {
        stack.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
    }

    func submit(_ followUp: String? = nil) {
        guard task == nil, !query.isEmpty else { return }
        let question = followUp ?? query
        if followUp == nil { onSubmit?(question) }
        if WorkoutCoachSearch.editsStartTime(question), let session = store.session {
            onEditStart?(WorkoutCoachSearch.proposedStart(question, current: Date(timeIntervalSince1970: session.startedAt / 1000)))
            return
        }
        lastQuestion = question
        let id = UUID()
        let sessionID = store.session?.id
        generation = id
        let previous = history
        content = ""
        answer.setMarkdown("")
        answer.isHidden = true
        clearActions()
        status.text = AppLanguage.text("Looking at your training…")
        status.isHidden = false
        backgroundColor = Theme.surface
        stack.directionalLayoutMargins = .init(top: 14, leading: 16, bottom: 14, trailing: 16)
        ask.isHidden = true
        identity.isHidden = false
        stop.isHidden = false
        window?.endEditing(true)
        onHeightChange?()
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let followUps = try await respond(question, previous) { [weak self] chunk in
                    guard let self, self.generation == id else { return }
                    self.content += chunk
                    if Date().timeIntervalSince(self.lastRender) > 0.1 { self.renderText(streaming: true) }
                }
                try Task.checkCancellation()
                guard generation == id else { return }
                guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ConvexError(message: "Coach finished without an answer. Try again.") }
                history = Array((previous + [CoachChatMessage(role: .user, content: question), CoachChatMessage(role: .assistant, content: content)]).suffix(6))
                renderText(streaming: false)
                status.isHidden = true
                let sameWorkout = store.session?.id == sessionID
                let plan = sameWorkout ? WorkoutCoachSearch.workoutPlan(in: content) : nil
                if let plan, let sessionID { addWorkoutPlan(plan, sessionID: sessionID) }
                let recommended = sameWorkout && plan == nil ? WorkoutCoachSearch.recommendations(content, catalog: store.catalog) : []
                let options = sameWorkout && plan == nil && recommended.isEmpty
                    ? WorkoutCoachSearch.libraryOptions(for: question, reply: content, catalog: store.catalog, recent: store.recent)
                    : []
                if !options.isEmpty {
                    let label = UILabel()
                    label.text = AppLanguage.text("From your library")
                    label.font = .preferredFont(forTextStyle: .subheadline)
                    label.textColor = .secondaryLabel
                    label.adjustsFontForContentSizeCategory = true
                    exercises.addArrangedSubview(label)
                }
                for exercise in recommended + options {
                    if let entry = store.session?.exercises.first(where: { $0.exerciseId == exercise.id }),
                       !["cardio", "activity", "holds"].contains(entry.exerciseType),
                       let proposed = WorkoutCoachSearch.proposedSet(in: content, exerciseID: exercise.id) {
                        addSetAction(proposed, exercise: entry)
                    } else {
                        addExerciseRow(exercise)
                    }
                }
                suggestions.setPrompts(Array(followUps.prefix(2)))
                suggestions.isHidden = followUps.isEmpty
                addAction(AppLanguage.text("Ask a follow-up")) { [weak self] in
                    guard let self else { return }
                    self.onContinue?(self.history)
                }
                CoachStyle.reveal(exercises)
                CoachStyle.reveal(actions)
                UIAccessibility.post(notification: .announcement, argument: AppLanguage.text("Coach’s answer is ready"))
            } catch {
                guard generation == id else { return }
                content = ""
                answer.isHidden = true
                status.text = error.localizedDescription
                status.isHidden = false
                addAction(AppLanguage.text("Try again")) { [weak self] in self?.submit(question) }
            }
            guard generation == id else { return }
            task = nil
            stop.isHidden = true
            onHeightChange?()
        }
    }

    private func renderText(streaming: Bool) {
        lastRender = Date()
        let prose = WorkoutCoachSearch.prose(content, streaming: streaming, catalog: store.catalog)
        answer.setMarkdown(prose)
        answer.isHidden = prose.isEmpty
        onHeightChange?()
    }

    private func addWorkoutPlan(_ block: CoachPlanBlock, sessionID: String) {
        let state = CoachPlanState(block: block)
        let plan = state.workoutPlan(id: block.id, title: block.title, comments: block.comments, indices: state.pending)
        // Validate before formatting or importing model-provided targets.
        guard plan.exercises.allSatisfy({ entry in
            entry.sets.allSatisfy { set in
                (set.reps.map { (1...999).contains($0) && $0.rounded() == $0 } ?? true)
                    && (set.durationSeconds.map { (0.001...86_400).contains($0) } ?? true)
                    && (set.durationMinutes.map { (0.001...1_440).contains($0) } ?? true)
                    && (set.weightLb.map { (0...5_000).contains($0) } ?? true)
                    && (set.distanceMiles.map { (0...1_000).contains($0) } ?? true)
            }
        }) else {
            status.text = AppLanguage.text("This plan has invalid set targets. Ask Coach to revise it.")
            status.isHidden = false
            return
        }
        let title = UILabel()
        title.text = block.title
        title.font = .preferredFont(forTextStyle: .title3)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.accessibilityTraits.insert(.header)
        exercises.addArrangedSubview(title)

        for entry in plan.exercises {
            let label = UILabel()
            label.text = entry.exerciseName
            label.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            let sets = SetSummaryLabel(style: .compact) {
                SetSummary(entry.sets.map(\.summarySet), collapse: true)
            }
            let row = UIStackView(arrangedSubviews: [label, sets])
            row.axis = .vertical
            row.spacing = 2
            exercises.addArrangedSubview(row)
        }

        var config = Self.glassButton()
        config.title = AppLanguage.text("Add full workout")
        config.image = UIImage(systemName: "plus")
        config.imagePadding = 8
        config.titleLineBreakMode = .byWordWrapping
        let button = UIButton(configuration: config)
        button.accessibilityIdentifier = "workoutSearch.addPlan"
        let responseID = generation
        button.addAction(UIAction { [weak self, weak button] _ in
            guard let self, let button, button.isEnabled, self.generation == responseID else { return }
            button.isEnabled = false
            self.status.isHidden = true
            Task {
                do {
                    let missing = try await self.store.importPlan(plan, into: sessionID)
                    guard self.generation == responseID else { return }
                    button.configuration?.title = AppLanguage.text(missing.isEmpty ? "Plan added" : "Matching exercises added")
                    button.configuration?.image = UIImage(systemName: "checkmark")
                    if !missing.isEmpty {
                        self.status.text = String(format: AppLanguage.text("Not in your library: %@"), missing.joined(separator: ", "))
                        self.status.isHidden = false
                    }
                    UINotificationFeedbackGenerator().notificationOccurred(missing.isEmpty ? .success : .warning)
                } catch {
                    guard self.generation == responseID else { return }
                    button.isEnabled = true
                    self.status.text = error.localizedDescription
                    self.status.isHidden = false
                }
                self.onHeightChange?()
            }
        }, for: .primaryActionTriggered)
        exercises.addArrangedSubview(button)
    }

    private func addSetAction(_ set: CoachExerciseListBlock.ProposedSet, exercise: SessionExercise) {
        let button = UIButton(type: .system)
        let sessionID = store.session?.id
        var config = Self.glassButton()
        config.image = UIImage(systemName: "plus")
        config.imagePadding = 6
        let summary = SetSummary([.init(reps: Double(set.reps), weightLb: set.weightLb)])
        config.title = String(format: AppLanguage.text("Log %@"), summary.text)
        config.subtitle = exercise.name
        button.configuration = config
        button.accessibilityLabel = exercise.name + ", " + String(format: AppLanguage.text("Log %@"), summary.accessibilityLabel)
        button.addAction(UIAction { [weak self, weak button] _ in
            guard let self, let button, button.isEnabled, store.session?.id == sessionID else { return }
            button.isEnabled = false
            Task {
                do {
                    try await self.store.log(sessionExerciseId: exercise.id, kind: "strength", reps: Double(set.reps), load: set.weightLb)
                    button.configuration?.title = AppLanguage.text("Set logged")
                    button.configuration?.image = UIImage(systemName: "checkmark")
                    button.accessibilityLabel = exercise.name + ", " + AppLanguage.text("Set logged")
                } catch {
                    button.isEnabled = true
                    self.status.text = error.localizedDescription
                    self.status.isHidden = false
                }
                self.onHeightChange?()
            }
        }, for: .primaryActionTriggered)
        exercises.addArrangedSubview(button)
    }

    private func addExerciseRow(_ exercise: CatalogExercise) {
        let button = UIButton(type: .system)
        let sessionID = store.session?.id
        let added = store.session?.sessionExerciseId(for: exercise.id) != nil
        let prescription = WorkoutCoachSearch.prescription(for: exercise, in: content)
        let source = ExerciseIcon.source(for: exercise)
        let tint = ExerciseIcon.color(for: exercise.name)
        func artwork(_ image: UIImage?) -> UIImage? {
            image?.preparingThumbnail(of: CGSize(width: 34, height: 34))?.withTintColor(tint, renderingMode: .alwaysOriginal)
        }
        var config = UIButton.Configuration.filled()
        config.title = exercise.displayName
        config.subtitle = prescription ?? AppLanguage.text(added ? "In this workout" : "Add to workout")
        config.titleTextAttributesTransformer = .init { attributes in
            var result = attributes
            result.font = UIFont.preferredFont(forTextStyle: .headline)
            return result
        }
        config.subtitleTextAttributesTransformer = .init { attributes in
            var result = attributes
            result.foregroundColor = UIColor.secondaryLabel
            result.font = UIFont.preferredFont(forTextStyle: .caption1)
            return result
        }
        config.titlePadding = 3
        config.titleLineBreakMode = .byWordWrapping
        config.image = artwork(ExerciseIcon.placeholder(for: source))
        config.imagePadding = 12
        config.baseForegroundColor = .label
        config.baseBackgroundColor = Theme.secondarySurface
        config.background.cornerRadius = 16
        config.cornerStyle = .fixed
        config.contentInsets = .init(top: 12, leading: 12, bottom: 12, trailing: 76)
        config.titleAlignment = .leading
        button.contentHorizontalAlignment = .leading
        button.configuration = config
        button.accessibilityLabel = added ? exercise.displayName
            : String(format: AppLanguage.text("Add %@ to workout"), exercise.displayName)
        button.accessibilityValue = config.subtitle
        if case .remote(let url) = source {
            ExerciseIcon.load(url) { [weak button] image in
                if let image { button?.configuration?.image = artwork(image) }
            }
        }
        let accessory = UIButton(configuration: Self.glassButton())
        accessory.configuration?.image = added ? UIImage(systemName: "checkmark") : nil
        accessory.configuration?.title = added ? nil : AppLanguage.text("Add")
        accessory.configuration?.contentInsets = .init(top: 4, leading: 8, bottom: 4, trailing: 8)
        accessory.configuration?.baseForegroundColor = Theme.exerciseAccent
        accessory.isUserInteractionEnabled = false
        accessory.isAccessibilityElement = false
        accessory.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(accessory)
        NSLayoutConstraint.activate([
            accessory.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -10),
            accessory.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            accessory.widthAnchor.constraint(equalToConstant: 58),
            accessory.heightAnchor.constraint(equalToConstant: 34)
        ])
        button.addAction(UIAction { [weak self, weak button] _ in
            guard let self, let button, store.session?.id == sessionID else { return }
            if store.session?.sessionExerciseId(for: exercise.id) != nil {
                onOpenExercise?(exercise)
                return
            }
            do {
                try store.addExercise(exercise.id)
                accessory.configuration?.title = nil
                accessory.configuration?.image = UIImage(systemName: "checkmark")
                button.configuration?.subtitle = prescription ?? AppLanguage.text("In this workout")
                button.accessibilityLabel = exercise.displayName
                button.accessibilityValue = button.configuration?.subtitle
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if !UIAccessibility.isReduceMotionEnabled { accessory.imageView?.addSymbolEffect(.bounce) }
            } catch {
                status.text = error.localizedDescription
                status.isHidden = false
            }
            onHeightChange?()
        }, for: .primaryActionTriggered)
        exercises.addArrangedSubview(button)
    }

    private func clearActions() {
        exercises.arrangedSubviews.forEach { $0.removeFromSuperview() }
        actions.arrangedSubviews.forEach { $0.removeFromSuperview() }
        suggestions.isHidden = true
    }
    private func addAction(_ title: String, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.cornerStyle = .capsule
        configuration.image = UIImage(systemName: "arrow.turn.down.right")
        configuration.imagePadding = 8
        configuration.baseForegroundColor = .secondaryLabel
        button.contentHorizontalAlignment = .leading
        button.configuration = configuration
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        actions.addArrangedSubview(button)
    }
}
