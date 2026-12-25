import UIKit

struct WorkoutPartner: Decodable {
    var userId: String
    var name: String
    var imageUrl: String?
}
struct PartnerWorkoutState: Decodable {
    struct Invitation: Decodable { var id: String; var status: String; var person: WorkoutPartner }
    /// One other person in the shared workout, with their sets.
    struct Partner: Decodable {
        var person: WorkoutPartner
        var sessionStatus: String
        /// Started the shared workout; only they can remove someone else.
        var isHost: Bool
        var exercises: [SessionExercise]
        var isActive: Bool { sessionStatus == "active" }
    }
    var sessionId: String?
    /// You, for your photo on the You / partner switch.
    var me: WorkoutPartner?
    /// The link itself, described by its first partner still training.
    var invitation: Invitation?
    /// Your own sets, so everyone shows side by side. Older payloads omit it.
    var ownExercises: [SessionExercise]?
    var friendExercises: [SessionExercise]
    var friendSessionStatus: String?
    /// Everyone else in the workout (up to three). Older servers send only
    /// `invitation` and `friendExercises`.
    var partners: [Partner]?
    var isHost: Bool?
    /// Whether one more person can join (four people at most).
    var canInvite: Bool?
    var maxParticipants: Int?

    /// Every partner, falling back to the single partner older servers send.
    var allPartners: [Partner] {
        if let partners { return partners }
        guard let invitation else { return [] }
        return [Partner(person: invitation.person, sessionStatus: friendSessionStatus ?? "completed", isHost: false, exercises: friendExercises)]
    }
    func partner(_ userId: String) -> Partner? { allPartners.first { $0.person.userId == userId } }
    var roomForMore: Bool { canInvite ?? (invitation == nil) }
}

/// One exercise of a linked workout, with each person's copy of it.
struct SharedExercise: Equatable {
    var exerciseId: String
    var name: String
    var exerciseType: String
    var own: SessionExercise?
    /// Partners' copies by user id.
    var partners: [String: SessionExercise] = [:]

    /// The partners' order first, then exercises only you have added.
    static func merge(own: [SessionExercise], partners: [PartnerWorkoutState.Partner]) -> [SharedExercise] {
        var result: [SharedExercise] = []
        for partner in partners {
            for exercise in partner.exercises {
                if let index = result.firstIndex(where: { $0.exerciseId == exercise.exerciseId && $0.partners[partner.person.userId] == nil }) {
                    result[index].partners[partner.person.userId] = exercise
                } else {
                    result.append(SharedExercise(exerciseId: exercise.exerciseId, name: exercise.name, exerciseType: exercise.exerciseType, own: nil, partners: [partner.person.userId: exercise]))
                }
            }
        }
        for exercise in own {
            if let index = result.firstIndex(where: { $0.exerciseId == exercise.exerciseId && $0.own == nil }) {
                result[index].own = exercise
            } else {
                result.append(SharedExercise(exerciseId: exercise.exerciseId, name: exercise.name, exerciseType: exercise.exerciseType, own: exercise))
            }
        }
        return result
    }

    /// "You 3 sets · Sasha 2 sets", one entry per person.
    func summary(partners: [WorkoutPartner]) -> String {
        func count(_ exercise: SessionExercise?) -> String {
            guard let exercise else { return "not added" }
            let sets = exercise.loggedSets.count
            return sets == 1 ? "1 set" : "\(sets) sets"
        }
        return (["You \(count(own))"] + partners.map { "\($0.firstName) \(count(self.partners[$0.userId]))" }).joined(separator: " · ")
    }
}

extension WorkoutPartner {
    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }

    /// "Sasha", "Sasha & Max", "Sasha, Max & Ira".
    static func names(_ people: [WorkoutPartner]) -> String {
        let names = people.map(\.firstName)
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " & " + last
    }
}

final class PartnerWorkoutViewController: UITableViewController {
    private let store: GymStore
    private var state: PartnerWorkoutState?
    private var candidates: [WorkoutPartner] = []
    private var shared: [SharedExercise] = []
    private var task: Task<Void, Never>?
    private var busy = false
    private var message = "Loading…"
    init(store: GymStore) { self.store = store; super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { nil }
    isolated deinit { task?.cancel() }
    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = Theme.pageBackground
        title = "Workout together"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        navigationItem.rightBarButtonItem = PartnerRefresh.barButton { [weak self] in await self?.refresh() }
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        task = Task {
            repeat {
                await refresh()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            } while !Task.isCancelled
        }
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); task?.cancel() }
    private func refresh() async {
        guard !busy else { return }
        do {
            let fresh: PartnerWorkoutState = try await store.featureQuery("sessionInvites:state")
            guard !Task.isCancelled else { return }
            state = fresh
            shared = SharedExercise.merge(own: fresh.ownExercises ?? [], partners: fresh.allPartners)
            candidates = fresh.roomForMore ? try await store.featureQuery("sessionInvites:candidates") : []
            message = store.session == nil ? "Start a workout to link with a friend." : "Follow each other in SGym to appear here. Linking shares exercises; your sets stay separate."
        } catch { message = error.localizedDescription }
        tableView.reloadData()
    }

    private enum Section { case action, people, exercises, invite, community }
    private var partners: [PartnerWorkoutState.Partner] { state?.invitation == nil ? [] : state?.allPartners ?? [] }
    private var isLinked: Bool { !partners.isEmpty }
    /// Unlinked: the action, people to invite, and Community for finding
    /// more. Linked: leave, who's in, the shared exercises, and room for a
    /// third and fourth person while there is space.
    private var sections: [Section] {
        guard isLinked else { return [.action, .invite, .community] }
        return [.action, .people, .exercises] + (state?.roomForMore == true ? [.invite] : [])
    }
    private var maxPeople: Int { state?.maxParticipants ?? 4 }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch sections[section] {
        case .action, .community: 1
        case .people: partners.count
        case .exercises: shared.count
        case .invite: candidates.count
        }
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch sections[section] {
        case .people: "Training together · \(partners.count + 1) of \(maxPeople)"
        case .exercises: "You & \(WorkoutPartner.names(partners.map(\.person)))"
        case .invite: isLinked ? "Add someone" : "Invite someone"
        default: nil
        }
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch sections[section] {
        case .action: message
        case .invite where isLinked: "Up to \(maxPeople) people can train together. Everyone needs to follow each other."
        case .community: "Follow someone; once they follow you back, they appear above."
        default: nil
        }
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var content = cell.defaultContentConfiguration()
        cell.accessoryType = .none
        switch sections[indexPath.section] {
        case .community:
            content.text = "Find people to follow"
            content.image = UIImage(systemName: "person.2.fill")
            cell.accessoryType = .disclosureIndicator
        case .action:
            // Two people keep the old wording; a group leaves instead.
            let leave = partners.count == 1 ? "Stop linking with \(partners[0].person.name)" : "Leave shared workout"
            content.text = busy ? "Saving…" : isLinked ? leave : "Link your workout"
            content.textProperties.color = isLinked ? .systemRed : .label
        case .people:
            let partner = partners[indexPath.row]
            content.text = partner.person.name
            content.secondaryText = [partner.isHost ? "Started this workout" : nil, partner.isActive ? "Training" : "Finished"]
                .compactMap { $0 }.joined(separator: " · ")
            content.image = UIImage(systemName: partner.isActive ? "figure.strengthtraining.traditional" : "checkmark.circle")
            cell.accessoryType = .detailButton
        case .exercises:
            let exercise = shared[indexPath.row]
            content.text = exercise.name
            content.secondaryText = exercise.summary(partners: partners.map(\.person))
            cell.accessoryType = .disclosureIndicator
        case .invite:
            content.text = candidates[indexPath.row].name
            cell.accessoryType = .detailButton
        }
        cell.contentConfiguration = content
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let section = sections[indexPath.section]
        if section == .community {
            navigationController?.pushViewController(CommunityViewController(store: store), animated: true)
            return
        }
        guard !busy else { return }
        switch section {
        case .exercises:
            guard let state, let sessionId = state.sessionId else { return }
            let active = partners.filter(\.isActive)
            guard !active.isEmpty else { return }
            navigationController?.pushViewController(PartnerExerciseViewController(store: store, ownSessionId: sessionId, me: state.me, partners: active.map(\.person), exercise: shared[indexPath.row]), animated: true)
        case .people:
            openProfile(partners[indexPath.row].person)
        case .action:
            guard let invitation = state?.invitation else { return }
            mutate("sessionInvites:remove", args: ["invitationId": invitation.id])
        case .invite:
            guard let sessionId = store.session?.id else { return }
            let person = candidates[indexPath.row]
            let title = isLinked ? "Add \(person.name)?" : "Link with \(person.name)?"
            let message = isLinked
                ? "This links their active workout to this one, or starts one for them. Everyone can record each other’s sets."
                : "This immediately links their active workout or starts one for them. Both of you can record each other’s sets."
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: isLinked ? "Add to workout" : "Link workouts", style: .default) { [weak self] _ in
                self?.mutate("sessionInvites:invite", args: ["sessionId": sessionId, "friendUserId": person.userId])
            })
            present(alert, animated: true)
        case .community:
            break
        }
    }
    /// The info button on a person opens their profile.
    override func tableView(_ tableView: UITableView, accessoryButtonTappedForRowWith indexPath: IndexPath) {
        switch sections[indexPath.section] {
        case .invite where candidates.indices.contains(indexPath.row): openProfile(candidates[indexPath.row])
        case .people where partners.indices.contains(indexPath.row): openProfile(partners[indexPath.row].person)
        default: break
        }
    }
    /// Whoever started the shared workout can take one person out of a group.
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard sections[indexPath.section] == .people, state?.isHost == true, partners.count > 1,
              partners.indices.contains(indexPath.row), let invitation = state?.invitation, !busy else { return nil }
        let person = partners[indexPath.row].person
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            self?.mutate("sessionInvites:remove", args: ["invitationId": invitation.id, "userId": person.userId])
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }
    private func openProfile(_ person: WorkoutPartner) {
        navigationController?.pushViewController(CommunityProfileViewController(store: store, userId: person.userId, name: person.name, imageUrl: person.imageUrl), animated: true)
    }
    private func mutate(_ path: String, args: [String: Any]) {
        busy = true; tableView.reloadData()
        Task {
            do {
                // Invite returns an id; remove returns an object.
                if path == "sessionInvites:invite" {
                    let _: String = try await store.featureMutation(path, args: args)
                    Analytics.track(.sharedSessionJoined, properties: ["role": "initiator"])
                }
                else { let _: Ack = try await store.featureMutation(path, args: args) }
                store.invalidatePartnerLink()
            } catch { showFeatureError(error) }
            busy = false
            await refresh()
        }
    }
}

/// One person's sets for a linked exercise. Reuses FastGym's UIKit rulers and
/// timed editors; the owner decides where each change is saved.
@MainActor
final class SetColumn {
    struct Actions {
        var save: (String, Double, Double, Double) -> Void
        var remove: (String) -> Void
        var duplicate: (String) -> Void
        var editNote: (String) -> Void
        var saveNote: (String, String) -> Void
        var add: () -> Void
    }
    let stack = UIStackView()
    private let empty = UILabel()
    private let emptyRow = UIView()
    private var rows: [String: SetRowView] = [:]
    private var timed: [String: TimedSetEditorView] = [:]
    private let kind: String
    private let actions: Actions
    /// SGym's glass "Add set" row, when the screen has no other add button.
    let addButton: PressableControl?

    /// Equipment type, so strength rows can offer the plate calculator.
    private let exerciseType: String?
    private let exerciseId: String?
    /// Lets the page float the typing shortcut bar (+2.5 … Done) over its content
    /// instead of leaving it on the keyboard's black accessory strip.
    var onShortcutBarChanged: ((UIView, Bool) -> Void)?

    init(kind: String, exerciseId: String? = nil, exerciseType: String? = nil, actions: Actions, addTitle: String? = nil) {
        self.kind = kind; self.exerciseId = exerciseId; self.exerciseType = exerciseType; self.actions = actions
        stack.axis = .vertical; stack.spacing = 8
        empty.font = .preferredFont(forTextStyle: .subheadline)
        empty.adjustsFontForContentSizeCategory = true
        empty.textColor = .secondaryLabel
        empty.numberOfLines = 0
        empty.textAlignment = .natural
        // Line the note up with the Add set row's icon and the section titles.
        emptyRow.addSubview(empty)
        empty.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            empty.topAnchor.constraint(equalTo: emptyRow.topAnchor, constant: 4),
            empty.bottomAnchor.constraint(equalTo: emptyRow.bottomAnchor, constant: -4),
            empty.leadingAnchor.constraint(equalTo: emptyRow.leadingAnchor, constant: 10),
            empty.trailingAnchor.constraint(equalTo: emptyRow.trailingAnchor, constant: -10),
        ])
        stack.addArrangedSubview(emptyRow)
        if let addTitle {
            let button = PressableControl()
            ExerciseLogViewController.styleAddSetButton(button, title: addTitle)
            button.addAction(UIAction { _ in actions.add() }, for: .touchUpInside)
            stack.addArrangedSubview(button)
            addButton = button
        } else {
            addButton = nil
        }
    }

    func flush() { rows.values.forEach { $0.flushSave() } }

    func render(_ sets: [SessionSet], emptyText: String?) {
        let ids = Set(sets.map(\.id))
        // A set added or removed on screen eases the page to its new height
        // (240 ms ease-out, no bounce) instead of jumping.
        let page = stack.window == nil || stack.isHidden ? nil : Self.page(of: stack)
        let animates = page != nil && ids != Set(rows.keys).union(timed.keys)
        if animates { UIView.performWithoutAnimation { page?.layoutIfNeeded() } }
        var added: [UIView] = []
        defer {
            if animates {
                let reduce = UIAccessibility.isReduceMotionEnabled
                added.forEach { $0.alpha = 0 }
                if reduce { UIView.performWithoutAnimation { page?.layoutIfNeeded() } }
                UIView.animate(withDuration: reduce ? 0.15 : 0.24, delay: 0, options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]) {
                    added.forEach { $0.alpha = 1 }
                    page?.layoutIfNeeded()
                }
            }
        }
        empty.text = emptyText
        emptyRow.isHidden = !sets.isEmpty || emptyText == nil
        for (id, row) in rows where !ids.contains(id) { row.removeFromSuperview(); rows[id] = nil }
        for (id, row) in timed where !ids.contains(id) { row.removeFromSuperview(); timed[id] = nil }
        for (index, set) in sets.enumerated() {
            let view: UIView
            if kind == "strength" {
                let row = rows[set.id] ?? SetRowView(setId: set.id, set: set.historySet, number: index + 1)
                if rows[set.id] == nil {
                    row.exerciseType = exerciseType
                    row.exerciseId = exerciseId
                    row.onShortcutBarChanged = onShortcutBarChanged
                    rows[set.id] = row
                    added.append(row)
                    let id = set.id, actions = actions
                    row.onSave = { reps, load in actions.save(id, reps, load, 0) }
                    row.onRemove = { actions.remove(id) }
                    row.onDuplicate = { actions.duplicate(id) }
                    row.onEditNote = { actions.editNote(id) }
                    row.onExpansionRequested = { [weak row] expanded in row?.setExpanded(expanded, animated: true) }
                }
                row.update(set: set.historySet, number: index + 1)
                row.setNote(set.notes)
                view = row
            } else {
                let seconds = Int(set.historySet.reps * (kind == "holds" ? 1 : 60))
                let row = timed[set.id] ?? TimedSetEditorView(setId: set.id, mode: .init(kind: kind), number: index + 1, seconds: seconds,
                                                              load: set.historySet.weight, hasLoad: true, weightLb: set.historySet.weightLb ?? 0)
                if timed[set.id] == nil {
                    row.onShortcutBarChanged = onShortcutBarChanged
                    timed[set.id] = row
                    added.append(row)
                    let id = set.id, actions = actions, holds = kind == "holds"
                    row.onCommit = { seconds, load, weightLb in actions.save(id, Double(seconds) / (holds ? 1 : 60), load, weightLb) }
                    row.onRemove = { actions.remove(id) }
                    row.onDuplicate = { actions.duplicate(id) }
                    row.onSaveNote = { note in actions.saveNote(id, note) }
                    if addButton == nil { row.onAdd = { actions.add() } }
                }
                row.update(seconds: seconds, load: set.historySet.weight, hasLoad: true, number: index + 1, weightLb: set.historySet.weightLb ?? 0)
                row.setNote(set.notes)
                view = row
            }
            // Keep rows in set order, after the empty label and before the add button.
            if stack.arrangedSubviews.firstIndex(of: view) != index + 1 {
                view.removeFromSuperview()
                stack.insertArrangedSubview(view, at: min(index + 1, stack.arrangedSubviews.count - (addButton == nil ? 0 : 1)))
            }
        }
    }

    /// The scroll view the column sits in, which lays the whole page out.
    private static func page(of view: UIView) -> UIView? {
        var current = view.superview
        while let candidate = current, !(candidate is UIScrollView) { current = candidate.superview }
        return current
    }
}

/// The header's refresh button on linked-workout screens.
@MainActor
enum PartnerRefresh {
    static let symbol = UIImage(systemName: "arrow.clockwise")
    static let label = "Refresh"

    /// Dims while `reload` runs, so a slow connection can't stack requests.
    static func barButton(_ reload: @escaping () async -> Void) -> UIBarButtonItem {
        let item = UIBarButtonItem(image: symbol)
        item.accessibilityLabel = AppLanguage.text(label)
        item.primaryAction = UIAction(image: symbol) { [weak item] _ in
            guard let item, item.isEnabled else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            item.isEnabled = false
            Task {
                await reload()
                item.isEnabled = true
            }
        }
        return item
    }
}

/// The partner's side of a linked exercise: their sets, polled every three
/// seconds while shown. Changes show at once and save in the background, in
/// order. Only the touched set is sent, with its base values, so concurrent
/// edits can be merged by SGym.
@MainActor
final class PartnerSetsEditor {
    let partner: WorkoutPartner
    private let store: GymStore
    let ownSessionId: String
    private let exerciseId: String
    private let kind: String
    private(set) var friendExercise: SessionExercise?
    /// Set once the link or either workout ends.
    private(set) var endedText: String?
    weak var host: UIViewController?
    /// Called after the partner's sets or the link change.
    var onChange: (() -> Void)?
    private(set) lazy var column = SetColumn(kind: kind, exerciseId: exerciseId, actions: .init(
        save: { [weak self] id, reps, load, weightLb in self?.save(id, reps: reps, load: load, weightLb: weightLb) },
        remove: { [weak self] id in self?.remove(id) },
        duplicate: { [weak self] id in self?.add(copy: id) },
        editNote: { [weak self] id in self?.editNote(id) },
        saveNote: { [weak self] id, note in self?.saveNote(id, note) },
        add: { [weak self] in self?.add() }), addTitle: addTitle)
    private let addTitle: String?
    private var tail: Task<Void, Never>?
    private var polling: Task<Void, Never>?
    private var writes = 0
    /// Bumped by every change made here, so a poll that started before it
    /// can't put older sets back.
    private var generation = 0
    /// Bumped when a save fails; changes queued behind it are dropped.
    private var epoch = 0
    /// Sets added here keep the id their row was made with; these are the
    /// ids SGym gave them.
    private var added: Set<String> = []
    private var serverIds: [String: String] = [:]

    private struct Saved: Decodable {
        struct Row: Decodable { var clientSetId: String; var setId: String }
        var sets: [Row]
    }

    var sets: [SessionSet] { friendExercise?.loggedSets ?? [] }
    var canAdd: Bool { endedText == nil && friendExercise != nil }

    init(store: GymStore, ownSessionId: String, partner: WorkoutPartner, exerciseId: String, kind: String, friend: SessionExercise?, addTitle: String? = nil) {
        self.store = store; self.ownSessionId = ownSessionId; self.partner = partner
        self.exerciseId = exerciseId; self.kind = kind; self.friendExercise = friend; self.addTitle = addTitle
    }
    isolated deinit { polling?.cancel() }

    func startPolling() {
        guard polling == nil else { return }
        polling = Task { [weak self] in
            repeat {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            } while !Task.isCancelled
        }
    }
    func stopPolling() {
        column.flush()
        polling?.cancel(); polling = nil
    }

    func render() {
        // Like your side, an empty exercise shows just the Add set row.
        column.render(sets, emptyText: friendExercise == nil ? "\(partner.firstName) hasn’t added this exercise yet." : nil)
        column.addButton?.isHidden = !canAdd
    }

    private func end(_ text: String) {
        endedText = text
        friendExercise = nil
        polling?.cancel(); polling = nil
        render(); onChange?()
    }

    /// Called with each state this editor loads, so a page with several
    /// partners can update the others from the same query.
    var onFetched: ((PartnerWorkoutState, Date) -> Void)?
    /// When this editor last changed a set, so an older shared fetch can't undo it.
    private var lastLocalChange = Date.distantPast

    func refresh() async {
        guard writes == 0, endedText == nil else { return }
        guard store.session?.id == ownSessionId else { end("Workout ended"); return }
        let started = generation, startedAt = Date()
        do {
            let state: PartnerWorkoutState = try await store.featureQuery("sessionInvites:state", args: ["sessionId": ownSessionId])
            guard writes == 0, started == generation, endedText == nil else { return }
            apply(state, fetchedAt: startedAt)
            onFetched?(state, startedAt)
        } catch { /* Keep editor values; the next write reports any lost access. */ }
    }

    /// This partner's sets from a state loaded here or by another editor.
    func apply(_ state: PartnerWorkoutState, fetchedAt: Date) {
        guard writes == 0, endedText == nil, fetchedAt >= lastLocalChange else { return }
        guard state.invitation != nil, let mine = state.partner(partner.userId), mine.isActive else { end("Workout link ended"); return }
        var fresh = mine.exercises.first { $0.exerciseId == exerciseId }
        if let sets = fresh?.sets {
            let rowIds = Dictionary(serverIds.map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            fresh?.sets = sets.map { set in
                var set = set
                if let rowId = rowIds[set.id] { set.id = rowId }
                return set
            }
        }
        guard fresh != friendExercise else { return }
        friendExercise = fresh
        render(); onChange?()
    }

    /// The header's refresh: saves what's pending, then loads their sets.
    func reload() async {
        column.flush()
        while let pending = tail {
            await pending.value
            if writes == 0 { break }
        }
        await refresh()
    }

    private func metrics(reps: Double, load: Double, weightLb: Double = 0) -> [String: Any] {
        switch kind {
        case "holds": ["kind": kind, "durationSeconds": reps.rounded(), "quality": load, "weightLb": weightLb]
        case "cardio": ["kind": kind, "durationMinutes": reps, "distanceMiles": load]
        case "activity": ["kind": kind, "durationMinutes": reps, "effort": load]
        default: ["kind": kind, "reps": reps.rounded(), "weightLb": load]
        }
    }
    /// The id SGym knows a set by; nil while a set added here is unsaved.
    private func serverId(_ id: String) -> String? {
        added.contains(id) ? serverIds[id] : id
    }
    private func change(_ body: (inout SessionExercise) -> Void) {
        guard var exercise = friendExercise else { return }
        body(&exercise)
        friendExercise = exercise
        render(); onChange?()
    }
    private func save(_ id: String, reps: Double, load: Double, weightLb: Double) {
        guard let set = friendExercise?.sets.first(where: { $0.id == id }) else { return }
        let base = metrics(reps: set.historySet.reps, load: set.historySet.weight, weightLb: set.historySet.weightLb ?? 0)
        var edited = set.metrics
        edited.set(kind: kind, reps: reps, load: load, weightLb: weightLb)
        guard edited != set.metrics else { return }
        change { exercise in
            if let index = exercise.sets.firstIndex(where: { $0.id == id }) { exercise.sets[index].metrics = edited }
        }
        enqueue(sets: [["clientSetId": id, "metrics": metrics(reps: reps, load: load, weightLb: weightLb), "baseMetrics": base]], removed: [])
    }
    private func remove(_ id: String) {
        guard friendExercise?.sets.contains(where: { $0.id == id }) == true else { return }
        change { $0.sets.removeAll { $0.id == id } }
        enqueue(sets: [], removed: [id])
    }
    private func editNote(_ id: String) {
        guard let set = friendExercise?.sets.first(where: { $0.id == id }) else { return }
        let editor = SetNoteView.editor(note: set.notes) { [weak self] note in self?.saveNote(id, note) }
        host?.present(editor, animated: true)
    }

    private func saveNote(_ id: String, _ note: String) {
        guard let set = friendExercise?.sets.first(where: { $0.id == id }) else { return }
        let base = metrics(reps: set.historySet.reps, load: set.historySet.weight, weightLb: set.historySet.weightLb ?? 0)
        change { exercise in
            if let index = exercise.sets.firstIndex(where: { $0.id == id }) { exercise.sets[index].notes = note }
        }
        enqueue(sets: [["clientSetId": id, "metrics": base, "baseMetrics": base, "notes": note, "baseNotes": set.notes ?? ""]], removed: [])
    }
    func add(copy id: String? = nil, previous: HistorySet? = nil) {
        guard canAdd, let friendExercise else { return }
        let source = previous ?? id.flatMap { id in friendExercise.sets.first { $0.id == id } }?.historySet ?? friendExercise.loggedSets.last?.historySet
        let reps = source?.reps ?? (kind == "strength" ? 8 : 1), load = source?.weight ?? 0, weightLb = source?.weightLb ?? 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let rowId = UUID().uuidString
        var values = SetMetrics.empty
        values.set(kind: kind, reps: reps, load: load, weightLb: weightLb)
        added.insert(rowId)
        change { $0.sets.append(SessionSet(id: rowId, order: ($0.sets.last?.order ?? 0) + 1, metrics: values)) }
        enqueue(sets: [["clientSetId": rowId, "metrics": metrics(reps: reps, load: load, weightLb: weightLb)]], removed: [])
    }
    /// Sends one change after the ones before it. `sets` and `removed` name
    /// sets by row id; SGym's ids are filled in when the change is sent, since
    /// a set added a moment ago gets its id from the save ahead of it.
    private func enqueue(sets: [[String: Any]], removed: [String]) {
        guard endedText == nil, let sessionExerciseId = friendExercise?.id else { return }
        writes += 1; generation += 1
        lastLocalChange = Date()
        let previous = tail, queuedIn = epoch
        tail = Task {
            await previous?.value
            if queuedIn == epoch {
                let removedIds = removed.compactMap(serverId)
                let payload = sets.map { set in
                    var set = set
                    if let id = set["clientSetId"] as? String, let known = serverId(id) { set["setId"] = known }
                    return set
                }
                if !payload.isEmpty || !removedIds.isEmpty {
                    do {
                        let saved: Saved = try await store.featureMutation("sessionInvites:savePartnerSets", args: ["sessionId": ownSessionId, "sessionExerciseId": sessionExerciseId, "sets": payload, "removedSetIds": removedIds])
                        for row in saved.sets where added.contains(row.clientSetId) { serverIds[row.clientSetId] = row.setId }
                    } catch {
                        epoch += 1
                        host?.showFeatureError(error)
                    }
                }
            }
            writes -= 1
            // Their own changes, or what SGym kept after a failed save.
            if writes == 0 { await refresh() }
        }
    }
}

extension SetMetrics {
    static var empty: SetMetrics {
        // Every field defaults to zero when missing.
        (try? JSONDecoder().decode(SetMetrics.self, from: Data("{}".utf8)))!
    }

    /// Writes an editor's two numbers into the fields its kind uses.
    mutating func set(kind: String, reps: Double, load: Double, weightLb: Double = 0) {
        self.kind = kind
        switch kind {
        case "holds": durationSeconds = reps.rounded(); quality = load; self.weightLb = weightLb
        case "cardio": durationMinutes = reps; distanceMiles = load
        case "activity": durationMinutes = reps; effort = load
        default: self.reps = reps.rounded(); self.weightLb = load
        }
    }
}

/// "You | Sasha · 2 | Max" with everyone's profile photos: picks whose sets
/// a linked exercise shows. Segment 0 is you; segment i is `partners[i - 1]`.
/// A native segmented control, 44 pt tall; each segment is drawn as one
/// image (photo and name) because segments can't hold both.
@MainActor
final class PartnerSidePicker: UISegmentedControl {
    private let names: [String]
    private var initialsText: [String]
    private var photos: [UIImage?]
    private var urls: [URL?]
    private var counts: [Int]
    private static let photoSize: CGFloat = 24
    /// Widest name, so three or four people still fit across a phone.
    private var maxTextWidth: CGFloat { names.count <= 2 ? 120 : names.count == 3 ? 70 : 46 }

    convenience init(me: WorkoutPartner?, partner: WorkoutPartner) {
        self.init(me: me, partners: [partner])
    }

    init(me: WorkoutPartner?, partners: [WorkoutPartner]) {
        names = ["You"] + partners.map(\.firstName)
        initialsText = [ProfileAvatar.initials(me?.name ?? "You")] + partners.map { ProfileAvatar.initials($0.name) }
        photos = Array(repeating: nil, count: partners.count + 1)
        urls = Array(repeating: nil, count: partners.count + 1)
        counts = Array(repeating: 0, count: partners.count + 1)
        super.init(frame: .zero)
        for (index, name) in names.enumerated() { insertSegment(withTitle: name, at: index, animated: false) }
        selectedSegmentIndex = 0
        heightAnchor.constraint(equalToConstant: 44).isActive = true
        for (index, url) in ([me?.imageUrl] + partners.map(\.imageUrl)).enumerated() {
            guard let url = url.flatMap(URL.init(string:)) else { continue }
            urls[index] = url
            photos[index] = ProfileAvatar.cached(url)
            if photos[index] == nil {
                ProfileAvatar.load(url) { [weak self] image in
                    guard let self, let image, self.urls[index] == url else { return }
                    self.photos[index] = image
                    self.redraw()
                }
            }
        }
        // Segments look the same selected or not, so the native thumb slide
        // is the only motion; redrawing on selection made the thumb ghost.
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in self.redraw() }
        redraw()
    }
    required init?(coder: NSCoder) { nil }

    func select(_ index: Int, animated: Bool) {
        selectedSegmentIndex = index
    }

    func setCounts(own: Int, friend: Int) { setCounts([own, friend]) }

    /// Set counts in segment order: yours, then each partner's.
    func setCounts(_ values: [Int]) {
        let values = (0..<counts.count).map { values.indices.contains($0) ? values[$0] : 0 }
        guard counts != values else { return }
        counts = values
        redraw()
    }

    private func title(_ index: Int) -> String {
        counts[index] == 0 ? names[index] : "\(names[index]) · \(counts[index])"
    }

    private func redraw() {
        for index in names.indices {
            let text = title(index)
            setImage(Self.segmentImage(text: text, photo: photos[index], initials: initialsText[index],
                                       selected: true, maxTextWidth: maxTextWidth, traits: traitCollection), forSegmentAt: index)
            let segment = index == 0 ? "Your sets" : "\(names[index])’s sets"
            imageForSegment(at: index)?.accessibilityLabel = counts[index] == 0 ? segment : "\(segment), \(counts[index])"
        }
    }

    /// The photo (or initials) and the name, in the segment's text colors.
    private static func segmentImage(text: String, photo: UIImage?, initials: String, selected: Bool, maxTextWidth: CGFloat, traits: UITraitCollection) -> UIImage {
        let font = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).withWeight(selected ? .semibold : .medium)
        let color = (selected ? UIColor.label : UIColor.secondaryLabel).resolvedColor(with: traits)
        let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let textSize = attributed.size()
        let spacing: CGFloat = maxTextWidth < 100 ? 5 : 7
        let size = CGSize(width: ceil(photoSize + spacing + min(textSize.width, maxTextWidth)), height: max(photoSize, ceil(textSize.height)))
        let format = UIGraphicsImageRendererFormat(for: traits)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let circle = CGRect(x: 0, y: (size.height - photoSize) / 2, width: photoSize, height: photoSize)
            let path = UIBezierPath(ovalIn: circle)
            if let photo {
                UIGraphicsGetCurrentContext()?.saveGState()
                path.addClip()
                let scale = max(photoSize / photo.size.width, photoSize / photo.size.height)
                let drawn = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
                photo.draw(in: CGRect(x: circle.midX - drawn.width / 2, y: circle.midY - drawn.height / 2, width: drawn.width, height: drawn.height),
                           blendMode: .normal, alpha: selected ? 1 : 0.7)
                UIGraphicsGetCurrentContext()?.restoreGState()
            } else {
                Theme.secondarySurface.resolvedColor(with: traits).setFill()
                path.fill()
                let label = NSAttributedString(string: initials, attributes: [.font: UIFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: UIColor.secondaryLabel.resolvedColor(with: traits)])
                let labelSize = label.size()
                label.draw(at: CGPoint(x: circle.midX - labelSize.width / 2, y: circle.midY - labelSize.height / 2))
            }
            attributed.draw(with: CGRect(x: photoSize + spacing, y: (size.height - textSize.height) / 2, width: size.width - photoSize - spacing, height: textSize.height),
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }
        return image.withRenderingMode(.alwaysOriginal)
    }
}

/// A linked exercise with a You / partner switch (one segment per partner),
/// opened from Workout together. Your sets save through the normal workout store.
final class PartnerExerciseViewController: UIViewController {
    private let store: GymStore
    private let ownSessionId: String
    private let exerciseId: String
    private let exerciseType: String
    private let picker: PartnerSidePicker
    private let scroll = UIScrollView()
    /// Holds every column; hidden ones collapse, so only the visible side scrolls.
    private let content = UIStackView()
    private lazy var ownColumn = SetColumn(kind: kind, exerciseId: exerciseId, exerciseType: exerciseType, actions: .init(
        save: { [weak self] id, reps, load, weightLb in self?.saveOwn(id, reps: reps, load: load, weightLb: weightLb) },
        remove: { [weak self] id in self?.ownWrite("Couldn’t delete the set") { try await $0.removeSet(id) } },
        duplicate: { [weak self] id in self?.ownWrite("Couldn’t copy the set") { try await $0.duplicateSet(id) } },
        editNote: { [weak self] id in self?.editOwnNote(id) },
        saveNote: { [weak self] id, note in self?.saveOwnNote(id, note) },
        add: { [weak self] in self?.addOwn() }))
    /// One editor per partner, in the picker's order after "You".
    private let editors: [PartnerSetsEditor]
    private var observer: UUID?
    private var addItem: UIBarButtonItem?
    private weak var shortcutBar: UIView?
    /// 0 is you; `i` is `editors[i - 1]`.
    private var side: Int
    private var shownEditor: PartnerSetsEditor? { side > 0 && editors.indices.contains(side - 1) ? editors[side - 1] : nil }
    private var kind: String { ["holds", "cardio", "activity"].contains(exerciseType) ? exerciseType : "strength" }
    private var ownExercise: SessionExercise? {
        guard store.session?.id == ownSessionId else { return nil }
        return store.session?.exercises.first { $0.exerciseId == exerciseId }
    }

    convenience init(store: GymStore, ownSessionId: String, me: WorkoutPartner?, partner: WorkoutPartner, exercise: SharedExercise) {
        self.init(store: store, ownSessionId: ownSessionId, me: me, partners: [partner], exercise: exercise)
    }

    init(store: GymStore, ownSessionId: String, me: WorkoutPartner?, partners: [WorkoutPartner], exercise: SharedExercise) {
        self.store = store; self.ownSessionId = ownSessionId
        exerciseId = exercise.exerciseId; exerciseType = exercise.exerciseType
        let kind = ["holds", "cardio", "activity"].contains(exercise.exerciseType) ? exercise.exerciseType : "strength"
        editors = partners.map { partner in
            PartnerSetsEditor(store: store, ownSessionId: ownSessionId, partner: partner, exerciseId: exercise.exerciseId, kind: kind, friend: exercise.partners[partner.userId])
        }
        picker = PartnerSidePicker(me: me, partners: partners)
        // Open on the first partner with this exercise, since recording their
        // sets is why people come here.
        side = partners.firstIndex { exercise.partners[$0.userId] != nil }.map { $0 + 1 } ?? 0
        super.init(nibName: nil, bundle: nil)
        title = exercise.name
    }
    required init?(coder: NSCoder) { nil }
    isolated deinit {
        if let observer { store.stopObserving(observer) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        for editor in editors {
            editor.host = self
            editor.onChange = { [weak self] in self?.render() }
            // One poll refreshes every partner's column and count.
            editor.onFetched = { [weak self, weak editor] state, fetchedAt in
                self?.editors.forEach { if $0 !== editor { $0.apply(state, fetchedAt: fetchedAt) } }
            }
        }
        let floatBar: (UIView, Bool) -> Void = { [weak self] bar, visible in self?.setShortcutBar(bar, visible: visible) }
        ownColumn.onShortcutBarChanged = floatBar
        editors.forEach { $0.column.onShortcutBarChanged = floatBar }
        picker.select(side, animated: false)
        picker.addAction(UIAction { [weak self] _ in self?.switchSide() }, for: .valueChanged)
        picker.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        content.axis = .vertical
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(picker); view.addSubview(scroll); scroll.addSubview(content)
        content.addArrangedSubview(ownColumn.stack)
        editors.forEach { content.addArrangedSubview($0.column.stack) }
        NSLayoutConstraint.activate([
            picker.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            picker.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            picker.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: picker.bottomAnchor, constant: 8), scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12), content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            content.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20), content.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])
        addItem = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            if let editor = self.shownEditor { editor.add() } else { self.addOwn() }
        })
        navigationItem.rightBarButtonItems = [addItem, PartnerRefresh.barButton { [weak self] in
            guard let self else { return }
            self.ownColumn.flush()
            async let own: Void = self.store.refreshSession()
            for editor in self.editors { await editor.reload() }
            await own
        }].compactMap { $0 }
        observer = store.observe { [weak self] in self?.render() }
        editors.forEach { $0.render() }
        render()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        (shownEditor ?? editors.first)?.startPolling()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        ownColumn.flush(); editors.forEach { $0.stopPolling() }
    }

    private func switchSide() {
        let next = picker.selectedSegmentIndex
        guard next != side, next >= 0, next <= editors.count else { return }
        view.endEditing(true)
        ownColumn.flush(); editors.forEach { $0.column.flush() }
        // Only the shown partner polls; on your side the first one does, so counts stay live.
        editors.forEach { $0.stopPolling() }
        side = next
        (shownEditor ?? editors.first { $0.endedText == nil })?.startPolling()
        UISelectionFeedbackGenerator().selectionChanged()
        UIView.transition(with: content, duration: UIAccessibility.isReduceMotionEnabled ? 0.12 : 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.render()
        }
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: false)
    }

    private func render() {
        guard isViewLoaded else { return }
        if editors.allSatisfy({ $0.endedText != nil }), let ended = editors.first?.endedText {
            picker.isEnabled = false
            content.isHidden = true
            navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = false }
            title = ended
            return
        }
        // A partner who finished or left: their tab can't be chosen, and you
        // move back to your own sets if it was showing.
        for (index, editor) in editors.enumerated() { picker.setEnabled(editor.endedText == nil, forSegmentAt: index + 1) }
        if let shown = shownEditor, shown.endedText != nil {
            picker.select(0, animated: false)
            switchSide()
            return
        }
        let own = ownExercise
        let ownSets = own?.loggedSets ?? []
        picker.setCounts([ownSets.count] + editors.map(\.sets.count))
        ownColumn.render(ownSets, emptyText: own == nil ? "Not in your workout yet. Tap + to add it." : "No sets yet. Tap + to log one.")
        ownColumn.stack.isHidden = side != 0
        for (index, editor) in editors.enumerated() { editor.column.stack.isHidden = side != index + 1 }
        addItem?.isEnabled = shownEditor.map(\.canAdd) ?? true
        addItem?.accessibilityLabel = shownEditor.map { "Add \($0.partner.firstName)’s set" } ?? "Add your set"
    }

    // MARK: Your sets

    private func ownWrite(_ failure: String, _ body: @escaping (GymStore) async throws -> Void) {
        Task {
            do { try await body(store) } catch {
                let alert = UIAlertController(title: failure, message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                if presentedViewController == nil { present(alert, animated: true) }
            }
        }
    }
    private func saveOwn(_ id: String, reps: Double, load: Double, weightLb: Double) {
        guard let own = ownExercise else { return }
        let kind = kind
        ownWrite("Couldn’t update the set") { try await $0.updateSet(id, sessionExerciseId: own.id, kind: kind, reps: reps, load: load, weightLb: weightLb) }
    }
    private func editOwnNote(_ id: String) {
        guard let own = ownExercise, let set = own.sets.first(where: { $0.id == id }) else { return }
        let editor = SetNoteView.editor(note: set.notes) { [weak self] note in self?.saveOwnNote(id, note) }
        present(editor, animated: true)
    }
    private func saveOwnNote(_ id: String, _ note: String) {
        guard let own = ownExercise else { return }
        ownWrite("Couldn’t save the note") { try await $0.updateNotes(id, sessionExerciseId: own.id, notes: note) }
    }
    private func addOwn() {
        guard editors.contains(where: { $0.endedText == nil }) else { return }
        guard let own = ownExercise else {
            do { _ = try store.addExercise(exerciseId) } catch { showFeatureError(error) }
            return
        }
        let source = own.loggedSets.last?.historySet ?? editors.lazy.compactMap { $0.sets.last?.historySet }.first
        let kind = kind
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        ownWrite("Couldn’t log the set") {
            try await $0.log(sessionExerciseId: own.id, kind: kind, reps: source?.reps ?? (kind == "strength" ? 8 : 1),
                             load: source?.weight ?? 0, weightLb: source?.weightLb ?? 0)
        }
    }
}

extension PartnerExerciseViewController {
    /// Place the typing controls over the scrolling page, outside the system keyboard's background.
    fileprivate func setShortcutBar(_ bar: UIView, visible: Bool) {
        if visible {
            guard shortcutBar !== bar else { return }
            shortcutBar?.removeFromSuperview()
            shortcutBar = bar
            bar.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
                bar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
                bar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
                bar.heightAnchor.constraint(equalToConstant: bar.bounds.height),
            ])
        } else {
            guard shortcutBar === bar else { return }
            bar.removeFromSuperview()
            shortcutBar = nil
        }
        let inset = visible ? bar.bounds.height : 0
        scroll.contentInset.bottom = inset
        scroll.verticalScrollIndicatorInsets.bottom = inset
    }
}
