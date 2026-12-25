import UIKit

/// `sessionCoach:nextExercise`: what to do next, from the person's habits,
/// this week's gaps, and followed people training now. See `docs/next-exercise-suggestions.md`.
struct NextExercises: Codable, Equatable {
    struct Item: Codable, Equatable {
        var exerciseId: String
        var name: String
        /// "habit", "gap" or "others".
        var source: String
        /// Only newer server responses explicitly verify a live social suggestion.
        var isLive: Bool?
        /// Habit: the exercise this one usually follows; nil for the usual opener.
        var afterExerciseId: String?
        var afterExerciseName: String?
        var muscleName: String?
        var weekSets: Int?
        var targetSets: Int?
        var personName: String?
        var performedAt: Double?
        var athletes: Int?
    }

    /// The exercise these suggestions follow; nil before the first exercise.
    var anchorExerciseId: String?
    /// Logged sets after which the anchor counts as finished.
    var anchorUsualSets: Int
    /// How many exercises the person's workouts usually have.
    var usualExerciseCount: Int?
    var items: [Item]

    struct Strip: Equatable {
        var items: [Item]
        /// Set once the workout has reached its usual number of exercises.
        var usualExerciseCount: Int?
    }

    /// What to show for a workout with these exercises (in order, with logged
    /// set counts), or nil when nothing should show: while the last exercise
    /// is still being logged, or when the answer is for another exercise.
    func strip(for exercises: [(exerciseId: String, sets: Int)], hidden: Set<String>, available: Set<String>, hasActiveSession: Bool = false) -> Strip? {
        let inWorkout = Set(exercises.map(\.exerciseId))
        let shown = items.filter {
            ($0.source != "others" || (hasActiveSession && $0.isLive == true)) &&
            !inWorkout.contains($0.exerciseId) && !hidden.contains($0.exerciseId) && available.contains($0.exerciseId)
        }
        guard let last = exercises.last else {
            return anchorExerciseId == nil && !shown.isEmpty ? Strip(items: shown, usualExerciseCount: nil) : nil
        }
        guard anchorExerciseId == last.exerciseId, last.sets >= anchorUsualSets else { return nil }
        guard !shown.isEmpty else { return nil }
        return Strip(items: shown, usualExerciseCount: usualExerciseCount.flatMap { exercises.count >= $0 ? $0 : nil })
    }
}

extension NextExercises.Item {
    /// The one line under the name that says why this is suggested.
    func reason(afterName: String?, now: Date = Date()) -> String {
        switch source {
        case "habit":
            guard afterExerciseId != nil, let afterName = afterName ?? afterExerciseName else {
                return AppLanguage.text("Your usual start")
            }
            return String(format: AppLanguage.text("After %@"), afterName)
        case "gap":
            let muscle = muscleName.map { AppLanguage.displayName($0, category: "muscle") } ?? ""
            return String(format: AppLanguage.text("%@ · %d of %d sets"), muscle, weekSets ?? 0, targetSets ?? 0)
        default:
            if let personName {
                return "\(personName) · \(AppLanguage.text("Training now"))"
            }
            return AppLanguage.text("Training now")
        }
    }

    var symbolName: String {
        switch source {
        case "habit": return "repeat"
        case "gap": return "chart.bar.fill"
        default: return "person.2.fill"
        }
    }
}

/// Remembers which suggestions the person turned down, on this device.
/// A dismissed suggestion, or one passed over three times, stays hidden after
/// the same exercise for 30 days.
/// Whether exercise suggestions show at all, and which workout they were closed for.
enum NextExerciseSettings {
    private static let offKey = "FastGym.nextExercisesOff"
    private static let hiddenSessionKey = "FastGym.nextExercisesHiddenSession"

    /// Turned off from the workout's menu: no "Start with" or "Next" anywhere.
    static var isOff: Bool {
        get { UserDefaults.standard.bool(forKey: offKey) }
        set { UserDefaults.standard.set(newValue, forKey: offKey) }
    }

    static func isHidden(forSession id: String?) -> Bool {
        guard let id else { return false }
        return UserDefaults.standard.string(forKey: hiddenSessionKey) == id
    }

    static func hide(forSession id: String) {
        UserDefaults.standard.set(id, forKey: hiddenSessionKey)
    }
}

struct NextExerciseMemory {
    static let hideDays = 30.0
    static let ignoreLimit = 3
    private static let key = "FastGym.nextExerciseMemory"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Exercises not to suggest after `anchor` (nil: before the first exercise).
    func hidden(after anchor: String?, now: Date = Date()) -> Set<String> {
        let prefix = Self.prefix(anchor)
        return Set(entries(now: now).compactMap { key, entry in
            key.hasPrefix(prefix) && entry["hiddenAt"] != nil ? String(key.dropFirst(prefix.count)) : nil
        })
    }

    func dismiss(_ exerciseId: String, after anchor: String?, now: Date = Date()) {
        var all = entries(now: now)
        all[Self.prefix(anchor) + exerciseId] = ["hiddenAt": now.timeIntervalSince1970]
        defaults.set(all, forKey: Self.key)
    }

    /// Call when the person adds an exercise while suggestions were showing:
    /// the one they picked is cleared, the others count as passed over.
    func recordOutcome(shown: [String], picked: String?, after anchor: String?, now: Date = Date()) {
        var all = entries(now: now)
        for exerciseId in shown {
            let key = Self.prefix(anchor) + exerciseId
            if exerciseId == picked {
                all[key] = nil
                continue
            }
            var entry = all[key] ?? [:]
            guard entry["hiddenAt"] == nil else { continue }
            let ignored = (entry["ignored"] ?? 0) + 1
            entry = ignored >= Double(Self.ignoreLimit) ? ["hiddenAt": now.timeIntervalSince1970] : ["ignored": ignored]
            all[key] = entry
        }
        defaults.set(all, forKey: Self.key)
    }

    private static func prefix(_ anchor: String?) -> String { "\(anchor ?? "")>" }

    /// Saved entries, without the ones whose 30 days are over.
    private func entries(now: Date) -> [String: [String: Double]] {
        let saved = defaults.dictionary(forKey: Self.key) as? [String: [String: Double]] ?? [:]
        let cutoff = now.timeIntervalSince1970 - Self.hideDays * 86_400
        return saved.filter { ($0.value["hiddenAt"] ?? .greatestFiniteMagnitude) > cutoff }
    }
}

/// One suggested exercise, laid out like the muscle rows' cards: icon at the top,
/// name and reason at the bottom, and a small button to turn it down.
final class NextExerciseCard: UIControl {
    static let size = CGSize(width: 236, height: ExerciseCardRowCell.cardHeight)
    var onDismiss: (() -> Void)?

    private let icon = UIImageView()
    private let name = UILabel()
    private let reason = UILabel()
    private let reasonSymbol = UIImageView()
    private let dismiss = UIButton(type: .system)
    private var exerciseId: String?

    init(adaptsToHomeTextSize: Bool = false) {
        super.init(frame: .zero)
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous

        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        name.font = .systemFont(ofSize: 14, weight: .semibold)
        name.textColor = .label
        name.numberOfLines = 1
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.85
        reason.font = .systemFont(ofSize: 12, weight: .medium)
        reason.textColor = .secondaryLabel
        reason.adjustsFontSizeToFitWidth = true
        reason.minimumScaleFactor = 0.8
        if adaptsToHomeTextSize {
            name.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 14, weight: .semibold))
            reason.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 12, weight: .medium))
            for label in [name, reason] {
                label.adjustsFontForContentSizeCategory = true
                label.adjustsFontSizeToFitWidth = false
                label.numberOfLines = 0
            }
        }
        reasonSymbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        reasonSymbol.tintColor = Theme.accent
        reasonSymbol.contentMode = .center
        reasonSymbol.setContentHuggingPriority(.required, for: .horizontal)
        reasonSymbol.setContentCompressionResistancePriority(.required, for: .horizontal)

        let reasonRow = UIStackView(arrangedSubviews: [reasonSymbol, reason])
        reasonRow.spacing = 4
        reasonRow.alignment = .center
        let text = UIStackView(arrangedSubviews: [name, reasonRow])
        text.axis = .vertical
        text.spacing = 2
        text.alignment = adaptsToHomeTextSize ? .fill : .leading

        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "xmark")
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        configuration.baseForegroundColor = .tertiaryLabel
        dismiss.configuration = configuration
        dismiss.accessibilityLabel = AppLanguage.text("Don't suggest this")
        dismiss.addAction(UIAction { [weak self] _ in self?.onDismiss?() }, for: .touchUpInside)

        for view in [icon, text] as [UIView] {
            view.isUserInteractionEnabled = false
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        dismiss.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dismiss)
        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            adaptsToHomeTextSize
                ? text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
                : text.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            text.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            text.topAnchor.constraint(greaterThanOrEqualTo: icon.bottomAnchor, constant: 4),
            dismiss.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            // The 9 pt glyph is centred in a 32 pt target: its right edge
            // lands 10 pt in, matching the icon's leading inset.
            dismiss.trailingAnchor.constraint(equalTo: trailingAnchor, constant: (32 - 9) / 2 - 10),
            dismiss.widthAnchor.constraint(equalToConstant: 32),
            dismiss.heightAnchor.constraint(equalToConstant: 32),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) {
        nil
    }

    func configure(exercise: CatalogExercise, reason text: String, symbol: String) {
        exerciseId = exercise.id
        let source = ExerciseIcon.source(for: exercise)
        icon.tintColor = ExerciseIcon.color(for: exercise.name)
        icon.image = ExerciseIcon.placeholder(for: source)
        if case .remote(let url) = source {
            let id = exercise.id
            ExerciseIcon.load(url) { [weak self] image in
                guard let self, let image, self.exerciseId == id else { return }
                self.icon.image = image
            }
        }
        name.text = exercise.displayName
        reason.text = text
        reasonSymbol.image = UIImage(systemName: symbol)
        accessibilityLabel = exercise.displayName
        accessibilityValue = text
        accessibilityCustomActions = [UIAccessibilityCustomAction(name: AppLanguage.text("Don't suggest this")) { [weak self] _ in
            self?.onDismiss?()
            return true
        }]
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
            }
        }
    }
}

/// A titled sideways row of suggested exercises: Home's "Start with" and the
/// workout's "Next". The cards run to the screen edges past `margin`.
final class NextExerciseRowView: UIView {
    /// The header is as tall as its 30 pt close circle; the button's 44 pt
    /// touch target overhangs it rather than padding the row.
    static let headerHeight: CGFloat = GlassCircleButton.compactDiameter
    static let headerGap: CGFloat = 8
    static let height: CGFloat = headerHeight + headerGap + NextExerciseCard.size.height
    private let adaptsToHomeTextSize: Bool
    var onPick: ((CatalogExercise) -> Void)?
    var onDismiss: ((NextExercises.Item) -> Void)?
    /// VoiceOver name for the header's close button.
    var hideRowLabel: String {
        get { hideButton.accessibilityLabel ?? "" }
        set { hideButton.accessibilityLabel = newValue }
    }
    /// Hides the whole row. The header's close button shows only when this is set.
    var onHideRow: (() -> Void)? {
        didSet {
            hideButton.isHidden = onHideRow == nil
            applyInsets()
        }
    }
    /// The exercises in the row, in order, including ones scrolled out of view.
    private(set) var shownIDs: [String] = []
    /// The exercises whose cards are at least half on screen. Only these
    /// count as passed over; a card the person never scrolled to wasn't seen.
    var visibleIDs: [String] {
        guard let window, !isHidden else { return [] }
        return zip(shownIDs, cards.arrangedSubviews).compactMap { id, card in
            let frame = card.convert(card.bounds, to: window)
            return frame.intersection(window.bounds).width >= frame.width / 2 ? id : nil
        }
    }

    private let title = UILabel()
    private let note = UILabel()
    private let hideButton = GlassCircleButton(symbol: "xmark", label: AppLanguage.text("Hide for today"), pointSize: 12, diameter: GlassCircleButton.compactDiameter)
    private let row = UIScrollView()
    private let cards = UIStackView()
    private var signature = ""
    private var leading: NSLayoutConstraint!
    private var trailing: NSLayoutConstraint!
    private var rowLeading: NSLayoutConstraint!
    private var rowTrailing: NSLayoutConstraint!
    /// Where the title and the first card start, measured from this view's edge.
    var margin: CGFloat = 20 {
        didSet { if margin != oldValue { applyInsets() } }
    }
    /// How far the cards scroll past this view's edges, when it sits inside padded content.
    var overhang: CGFloat = 0 {
        didSet { if overhang != oldValue { applyInsets() } }
    }
    /// Extra inset for the title only, to match section titles that sit slightly inside their cards.
    var titleInset: CGFloat = 0 {
        didSet { if titleInset != oldValue { applyInsets() } }
    }
    var titleFont: UIFont {
        get { title.font }
        set { title.font = newValue }
    }
    /// In a column, two whole cards fill the width and the row turns a page at a time.
    var fitsColumn = false {
        didSet { if fitsColumn != oldValue { applyInsets() } }
    }
    /// A fixed card width; when nil, two cards span the width of three row cards.
    var fixedCardWidth: CGFloat? {
        didSet { if let fixedCardWidth { cardWidth = fixedCardWidth } else { setNeedsLayout() } }
    }
    private var cardWidth: CGFloat = NextExerciseCard.size.width {
        didSet {
            guard cardWidth != oldValue else { return }
            cardWidthConstraints.forEach { $0.constant = cardWidth }
        }
    }
    private var cardWidthConstraints: [NSLayoutConstraint] = []

    private func applyInsets() {
        leading.constant = margin + titleInset
        // The close circle is smaller than its touch target; line the circle,
        // not the target, up with the cards' trailing edge.
        let buttonSlack = hideButton.isHidden ? 0 : (44 - GlassCircleButton.compactDiameter) / 2
        trailing.constant = -margin + buttonSlack
        rowLeading.constant = -overhang
        // One extra gap makes a page as wide as two cards and their gaps.
        let pageGap = fitsColumn ? cards.spacing : 0
        rowTrailing.constant = overhang + pageGap
        row.contentInset = UIEdgeInsets(top: 0, left: margin + overhang, bottom: 0, right: margin + overhang + pageGap)
        row.isPagingEnabled = fitsColumn
        row.clipsToBounds = fitsColumn
        setNeedsLayout()
        row.contentOffset.x = -(margin + overhang)
    }

    init(adaptsToHomeTextSize: Bool = false) {
        self.adaptsToHomeTextSize = adaptsToHomeTextSize
        super.init(frame: .zero)
        title.font = .preferredFont(forTextStyle: .headline)
        title.accessibilityTraits = .header
        title.setContentHuggingPriority(.required, for: .horizontal)
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        note.font = .preferredFont(forTextStyle: .footnote)
        note.textColor = .secondaryLabel
        note.textAlignment = .right
        note.adjustsFontSizeToFitWidth = true
        note.minimumScaleFactor = 0.8
        if adaptsToHomeTextSize {
            title.adjustsFontForContentSizeCategory = true
            title.numberOfLines = 0
            title.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
            note.adjustsFontForContentSizeCategory = true
        }
        hideButton.accessibilityLabel = AppLanguage.text("Hide for today")
        hideButton.isHidden = true
        hideButton.setContentHuggingPriority(.required, for: .horizontal)
        hideButton.addAction(UIAction { [weak self] _ in self?.onHideRow?() }, for: .touchUpInside)
        let header = UIStackView(arrangedSubviews: [title, note, hideButton])
        header.spacing = 8
        header.alignment = .center

        row.showsHorizontalScrollIndicator = false
        row.alwaysBounceHorizontal = true
        row.clipsToBounds = false
        row.decelerationRate = .fast
        row.contentInset = UIEdgeInsets(top: 0, left: margin, bottom: 0, right: margin)
        cards.spacing = adaptsToHomeTextSize ? HomeSpacing.itemGap : ExerciseCardRowCell.spacing
        if adaptsToHomeTextSize { cards.alignment = .top }
        for view in [header, row, cards] as [UIView] { view.translatesAutoresizingMaskIntoConstraints = false }
        row.addSubview(cards)
        addSubview(header)
        addSubview(row)
        leading = header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin)
        trailing = header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin)
        rowLeading = row.leadingAnchor.constraint(equalTo: leadingAnchor)
        rowTrailing = row.trailingAnchor.constraint(equalTo: trailingAnchor)
        if adaptsToHomeTextSize {
            NSLayoutConstraint.activate([
                header.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.headerHeight),
                row.heightAnchor.constraint(equalTo: cards.heightAnchor),
            ])
        } else {
            NSLayoutConstraint.activate([
                header.heightAnchor.constraint(equalToConstant: Self.headerHeight),
                row.heightAnchor.constraint(equalToConstant: NextExerciseCard.size.height),
                cards.heightAnchor.constraint(equalToConstant: NextExerciseCard.size.height),
            ])
        }
        NSLayoutConstraint.activate([
            leading, trailing, rowLeading, rowTrailing,
            header.topAnchor.constraint(equalTo: topAnchor),
            row.topAnchor.constraint(equalTo: header.bottomAnchor, constant: Self.headerGap),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            cards.topAnchor.constraint(equalTo: row.contentLayoutGuide.topAnchor),
            cards.leadingAnchor.constraint(equalTo: row.contentLayoutGuide.leadingAnchor),
            cards.trailingAnchor.constraint(equalTo: row.contentLayoutGuide.trailingAnchor),
            cards.bottomAnchor.constraint(equalTo: row.contentLayoutGuide.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        // Two cards fill the same width as three row cards, so both show at once
        // and the second one ends on the grid's last column.
        let rowCard = ExerciseCardRowCell.cardWidth(for: bounds.width - margin * 2)
        if adaptsToHomeTextSize {
            let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            cardWidth = largeText ? max(200, bounds.width - margin * 2)
                : fitsColumn ? max(156, (bounds.width - cards.spacing) / 2) : fixedCardWidth ?? NextExerciseCard.size.width
        } else if fixedCardWidth == nil, rowCard > 0 {
            cardWidth = (rowCard * 3 + ExerciseCardRowCell.spacing) / 2
        }
        super.layoutSubviews()
    }

    /// Shows `strip`'s exercises under `title`. Items missing from the catalog are skipped.
    func update(title text: String, strip: NextExercises.Strip, catalog: [CatalogExercise]) {
        let byID = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let items = strip.items.filter { byID[$0.exerciseId] != nil }
        let reasons = items.map { $0.reason(afterName: $0.afterExerciseId.flatMap { byID[$0]?.displayName }) }
        let noteText = strip.usualExerciseCount.map { String(format: AppLanguage.text("That's your usual %d exercises"), $0) } ?? ""
        let next = ([text, noteText] + zip(items, reasons).map { "\($0.exerciseId):\($1)" }).joined(separator: "|")
        guard next != signature else { return }
        signature = next
        title.text = text
        note.text = noteText
        shownIDs = items.map(\.exerciseId)
        cards.arrangedSubviews.forEach { $0.removeFromSuperview() }
        cardWidthConstraints = []
        for (item, reason) in zip(items, reasons) {
            guard let exercise = byID[item.exerciseId] else { continue }
            let card = NextExerciseCard(adaptsToHomeTextSize: adaptsToHomeTextSize)
            card.configure(exercise: exercise, reason: reason, symbol: item.symbolName)
            card.addAction(UIAction { [weak self] _ in self?.onPick?(exercise) }, for: .touchUpInside)
            card.onDismiss = { [weak self] in self?.onDismiss?(item) }
            card.translatesAutoresizingMaskIntoConstraints = false
            let width = card.widthAnchor.constraint(equalToConstant: cardWidth)
            cardWidthConstraints.append(width)
            width.isActive = true
            let height = adaptsToHomeTextSize
                ? card.heightAnchor.constraint(greaterThanOrEqualToConstant: NextExerciseCard.size.height)
                : card.heightAnchor.constraint(equalToConstant: NextExerciseCard.size.height)
            height.isActive = true
            cards.addArrangedSubview(card)
        }
        row.contentOffset.x = -(margin + overhang)
    }
}
