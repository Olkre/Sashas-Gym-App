import SwiftUI
import UIKit

/// One set, ported from SGym's `SetRulerPicker`: a summary row
/// ("8 @ 135 lb" in value pills) with Copy and Remove, that expands into the
/// weight and reps rulers to edit the set in place.
///
/// A suggested row is SGym's draft: a sparkle, blue values, a light circling
/// its border, and Accept / Dismiss instead of Copy / Remove. Editing its
/// rulers accepts it with the edited values once they settle, as SGym does.
final class SetRowView: UIView {
    /// Saves edited values. Called after the rulers settle.
    var onSave: ((_ reps: Double, _ weight: Double) -> Void)?
    /// Copy, or Accept on a suggested row.
    var onDuplicate: (() -> Void)?
    /// Remove, or Dismiss on a suggested row.
    var onRemove: (() -> Void)?
    /// Strength rows expand; other kinds ask the controller to edit them.
    var onEditOther: (() -> Void)?
    var onExpansionRequested: ((Bool) -> Void)?
    /// Reorder drags: holding a row lifts it with its menu, and moving turns that into a drag.
    var onReorder: ((SetRowReordering.DragPhase, UIDragSession) -> Void)?
    var allowsReordering = false
    private var moveUp: (() -> Bool)?
    private var moveDown: (() -> Bool)?
    private var moveAccessibilityActions: [UIAccessibilityCustomAction] = []

    func setMoveActions(up: (() -> Bool)?, down: (() -> Bool)?) {
        let availabilityChanged = (moveUp == nil) != (up == nil) || (moveDown == nil) != (down == nil)
        moveUp = up
        moveDown = down
        guard availabilityChanged else { return }
        var actions = (header.accessibilityCustomActions ?? []).filter { old in
            !moveAccessibilityActions.contains { $0 === old }
        }
        moveAccessibilityActions = [
            up.map { _ in UIAccessibilityCustomAction(name: AppLanguage.text("Move up")) { [weak self] _ in self?.moveUp?() ?? false } },
            down.map { _ in UIAccessibilityCustomAction(name: AppLanguage.text("Move down")) { [weak self] _ in self?.moveDown?() ?? false } },
        ].compactMap { $0 }
        actions.insert(contentsOf: moveAccessibilityActions, at: max(0, actions.count - 1))
        header.accessibilityCustomActions = actions
    }

    func focusAfterMove(to position: Int) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .layoutChanged, argument: header)
        let message = String(format: AppLanguage.text("Moved to set %lld"), Int64(position))
        UIAccessibility.post(notification: .announcement, argument: message)
    }
    /// The "New best!" badge was tapped.
    var onReplayRecord: (() -> Void)?
    /// Add or edit this set's note (SGym's set comment).
    var onEditNote: (() -> Void)? {
        didSet { noteView.onTap = onEditNote }
    }

    static let suggestedTint = UIColor.systemBlue
    /// Height of the collapsed row (the header).
    static let headerHeight: CGFloat = 64

    /// Capture the laid-out row before hiding it for the arrival animation.
    func copyArrivalArtwork() -> (image: UIImage, values: CGRect)? {
        layoutIfNeeded()
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = traitCollection.displayScale
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            layer.render(in: context.cgContext)
        }
        let values: UIView = isStrength ? summary : otherSummary
        return (image, values.convert(values.bounds, to: self))
    }

    let setId: String
    private(set) var set: HistorySet
    private var number: Int
    private(set) var isExpanded = false
    private(set) var isSuggested: Bool
    /// A suggested set whose weight was changed with the plate calculator and not accepted yet.
    private(set) var hasUnacceptedEdit = false
    private var pendingSave: DispatchWorkItem?
    /// A store value that arrived mid-scrub.
    private var deferredStoreSet: HistorySet?
    /// Drag sideways on the reps or weight pill to change it.
    private var scrubbers: [SetValueScrubber] = []
    private var nudge: (pill: PaddedLabel, view: UIView, number: NudgeNumber)?
    private var nudgeCleanup: DispatchWorkItem?

    private let header = UIControl()
    /// Swipe left on a set to uncover its actions, like Home's workout rows.
    private let swipeActions = UIStackView()
    private let swipeTrash = UIButton(type: .system)
    private let swipePlates = UIButton(type: .system)
    private let swipeNote = UIButton(type: .system)
    private var swipeTrashWidth: NSLayoutConstraint?
    private var headerLeading: NSLayoutConstraint?
    private var headerTrailing: NSLayoutConstraint?
    private var swipeOffset: CGFloat = 0
    private var swipeStart: CGFloat = 0
    private var swipeArmed = false
    private let swipeFeedback = UIImpactFeedbackGenerator(style: .medium)
    /// So the list can close other rows when this one opens.
    var onSwipeReveal: (() -> Void)?
    var isSwipeRevealed: Bool { swipeOffset < 0 }
    private let headerBackground = UnevenRoundedView()
    private let beam = SuggestedBeamView()
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let summary = UIStackView()
    private let repsPill = PaddedLabel(insets: UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8))
    private let weightPill = PaddedLabel(insets: UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8))
    private let repsPillSurface = UIView()
    private let weightPillSurface = UIView()
    private lazy var repsPillWidth = repsPillSurface.widthAnchor.constraint(equalToConstant: 0)
    private lazy var weightPillWidth = weightPillSurface.widthAnchor.constraint(equalToConstant: 0)
    private var pillDrafts: [ObjectIdentifier: String] = [:]
    private let repsInput = PressableControl()
    private let weightInput = PressableControl()
    private let atLabel = UILabel()
    private let unitLabel = UILabel()
    /// A small gold trophy beside record-setting values. The clear hit area
    /// stays large enough to tap and replay the personal-record toast.
    private let recordBadge = UIButton(type: .system)
    private(set) var isRecord = false
    private let otherSummary = UILabel()
    private let copyButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)
    /// Equipment type of the exercise, which decides whether Plates is offered.
    var exerciseType: String? {
        get { rulers.exerciseType }
        set { rulers.exerciseType = newValue }
    }
    /// Exercise identifier, used to remember the bar weight per exercise.
    var exerciseId: String? {
        get { rulers.exerciseId }
        set { rulers.exerciseId = newValue }
    }
    var onShortcutBarChanged: ((UIView, Bool) -> Void)? {
        get { rulers.onShortcutBarChanged }
        set { rulers.onShortcutBarChanged = newValue }
    }

    private let rulers = RulerSetComposer()
    /// Clips the rulers while they reveal, so the cards keep their size and
    /// shape instead of being squashed by a collapsing stack.
    private let rulersClip = UIView()
    private let noteView = SetNoteView()
    private var headerRow: UIStackView!
    private let valueRow = PassthroughStackView()
    private var compactHeaderConstraints: [NSLayoutConstraint] = []
    private var stackedHeaderConstraints: [NSLayoutConstraint] = []
    private var valueHeights: [NSLayoutConstraint] = []
    private var inputHeights: [NSLayoutConstraint] = []
    /// Copies of the values while they travel between header and rulers.
    private var travelers: [UIView] = []
    private var travelHidden: [UIView] = []
    private var collapsedConstraint: NSLayoutConstraint!
    private var expandedConstraint: NSLayoutConstraint!

    /// The open editor reads as one card: these outer corners, with
    /// `innerRadius` at the seams between the header and the two rulers.
    static let outerRadius: CGFloat = 24
    static let innerRadius: CGFloat = 10
    static let rulerGap: CGFloat = 4

    private var isStrength: Bool { self.set.kind == "strength" }
    private var valueColor: UIColor { isSuggested ? Self.suggestedTint : .fitnessRulerAccent }

    static let valueFont = UIFont.roundedDigits(20, .semibold)
    static let textFont = HistoryChartView.rounded(20, .semibold)

    init(setId: String, set: HistorySet, number: Int, suggested: Bool = false) {
        self.setId = setId
        self.set = set
        self.number = number
        self.isSuggested = suggested
        super.init(frame: .zero)
        rulers.setNumber = number
        clipsToBounds = true

        rulers.cardBackgroundColor = Theme.setCardBackground
        headerBackground.fillColor = Theme.setCardBackground
        headerBackground.radii = (Self.outerRadius, Self.outerRadius)
        headerBackground.isUserInteractionEnabled = false
        headerBackground.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerBackground)
        beam.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(beam)

        icon.contentMode = .center
        titleLabel.font = HistoryChartView.rounded(18, .semibold)
        titleLabel.textColor = .label

        for width in [repsPillWidth, weightPillWidth] {
            width.priority = UILayoutPriority(751)
            width.isActive = true
        }
        for pill in [repsPill, weightPill] {
            pill.font = Self.valueFont
            pill.textAlignment = .center
            pill.clipsToBounds = true
        }
        atLabel.text = "@"
        unitLabel.text = WeightUnit.current.rawValue
        NotificationCenter.default.addObserver(self, selector: #selector(weightUnitChanged), name: WeightUnit.didChange, object: nil)
        for label in [atLabel, unitLabel] {
            label.font = Self.textFont
            label.textColor = .secondaryLabel
        }
        for (input, surface, pill, value) in [(repsInput, repsPillSurface, repsPill, RulerSetComposer.Value.reps),
                                              (weightInput, weightPillSurface, weightPill, .weight)] {
            // Keep the rounded fill separate from the text's redraw and roll.
            // Touches must reach `input` so scrubbing and typing still work;
            // PassthroughStackView only forwards hits that land on a UIControl.
            surface.isUserInteractionEnabled = false
            surface.layer.cornerRadius = 12
            surface.layer.cornerCurve = .continuous
            surface.translatesAutoresizingMaskIntoConstraints = false
            input.addSubview(surface)
            surface.addSubview(pill)
            pill.translatesAutoresizingMaskIntoConstraints = false
            let valueHeight = surface.heightAnchor.constraint(equalToConstant: 34)
            let inputHeight = input.heightAnchor.constraint(equalToConstant: 44)
            valueHeights.append(valueHeight)
            inputHeights.append(inputHeight)
            NSLayoutConstraint.activate([
                surface.leadingAnchor.constraint(equalTo: input.leadingAnchor),
                surface.trailingAnchor.constraint(equalTo: input.trailingAnchor),
                surface.centerYAnchor.constraint(equalTo: input.centerYAnchor),
                valueHeight,
                pill.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
                pill.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
                pill.topAnchor.constraint(equalTo: surface.topAnchor),
                pill.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
                inputHeight,
            ])
            input.accessibilityLabel = value == .reps ? AppLanguage.text("Type reps") : AppLanguage.text("Type weight")
            input.accessibilityTraits = .button
            input.addAction(UIAction { [weak self] _ in self?.beginTyping(value) }, for: .touchUpInside)
            let scrubber = SetValueScrubber(host: input, lifting: surface, allowsHold: true, kind: {
                value == .reps ? .reps : (WeightUnit.current == .kilograms ? .kilograms : .pounds)
            }, value: { [weak self] in
                guard let self else { return 0 }
                return value == .reps ? self.set.reps.rounded() : WeightUnit.current.display(pounds: self.set.weight)
            })
            scrubber.canBegin = { [weak self] in
                guard let self else { return false }
                return self.isStrength && !self.isExpanded && !self.rulers.isTyping
            }
            scrubber.accent = { [weak self] in self?.valueColor ?? .fitnessRulerAccent }
            scrubber.onBegin = { [weak self, weak pill] in
                guard let self, let pill else { return }
                let number = value == .reps ? self.set.reps.rounded() : WeightUnit.current.display(pounds: self.set.weight)
                self.prepareNudge(on: pill, number: number)
                if self.pendingSave != nil { self.holdSave() }
            }
            scrubber.onChange = { [weak self] number, isQuietNudge in
                self?.scrubbed(value, to: number, isQuietNudge: isQuietNudge)
            }
            scrubber.onReveal = { [weak self] in self?.clearNudge() }
            scrubber.onEnd = { [weak self] in self?.scrubEnded() }
            scrubbers.append(scrubber)
        }
        summary.addArrangedSubview(repsInput)
        summary.addArrangedSubview(atLabel)
        summary.addArrangedSubview(weightInput)
        summary.addArrangedSubview(unitLabel)
        var badge = UIButton.Configuration.plain()
        badge.image = UIImage(systemName: "trophy.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
        badge.baseForegroundColor = HistoryChartView.recordTint
        badge.contentInsets = .zero
        recordBadge.configuration = badge
        let badgeWidth = recordBadge.widthAnchor.constraint(equalToConstant: 44)
        badgeWidth.priority = UILayoutPriority(999)
        badgeWidth.isActive = true
        recordBadge.isHidden = true
        recordBadge.accessibilityLabel = AppLanguage.text("New best!")
        recordBadge.accessibilityHint = AppLanguage.text("Replays the personal record notification")
        recordBadge.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            self?.onReplayRecord?()
        }, for: .touchUpInside)
        recordBadge.setContentHuggingPriority(.required, for: .horizontal)
        recordBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
        summary.addArrangedSubview(recordBadge)
        summary.setCustomSpacing(0, after: unitLabel)
        summary.axis = .horizontal
        summary.alignment = .center
        summary.spacing = 4
        summary.setCustomSpacing(6, after: weightInput)
        otherSummary.adjustsFontSizeToFitWidth = true
        otherSummary.minimumScaleFactor = 0.7

        copyButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            self.triggerDuplicate()
        }, for: .touchUpInside)
        removeButton.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            self?.triggerRemove()
        }, for: .touchUpInside)
        for button in [copyButton, removeButton] {
            button.tintColor = .label
        }

        let row = PassthroughStackView(arrangedSubviews: [icon, titleLabel, summary, otherSummary, UIView(), copyButton, removeButton])
        row.axis = .horizontal
        row.alignment = .center
        // The spacer grows when room is available. A fixed gap on either
        // side of it would take width from the numbers on compact rows.
        row.spacing = 0
        row.setCustomSpacing(8, after: icon)
        row.setCustomSpacing(8, after: titleLabel)
        row.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(row)
        headerRow = row
        valueRow.alignment = .center
        valueRow.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(valueRow)
        valueRow.isHidden = true
        // Taps outside the buttons fall through to the header control.
        for view in [icon, titleLabel, otherSummary] { view.isUserInteractionEnabled = false }

        header.addAction(UIAction { [weak self] _ in self?.headerTapped() }, for: .touchUpInside)
        header.addAction(UIAction { [weak self] _ in self?.press(true) }, for: [.touchDown, .touchDragEnter])
        header.addAction(UIAction { [weak self] _ in self?.press(false) }, for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
        header.isAccessibilityElement = true
        header.accessibilityTraits = .button
        header.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: AppLanguage.text("Copy set")) { [weak self] _ in
                self?.triggerDuplicate()
                return true
            },
            UIAccessibilityCustomAction(name: AppLanguage.text("Add note")) { [weak self] _ in
                guard let self, !self.isSuggested, let onEditNote = self.onEditNote else { return false }
                onEditNote()
                return true
            },
            UIAccessibilityCustomAction(name: AppLanguage.text("Remove set")) { [weak self] _ in
                self?.triggerRemove()
                return true
            },
        ]

        if isStrength {
            header.accessibilityCustomActions?.insert(contentsOf: [
                UIAccessibilityCustomAction(name: AppLanguage.text("Type reps")) { [weak self] _ in
                    self?.beginTyping(.reps)
                    return true
                },
                UIAccessibilityCustomAction(name: AppLanguage.text("Type weight")) { [weak self] _ in
                    self?.beginTyping(.weight)
                    return true
                },
            ], at: 2)
        }

        rulers.alpha = 0
        rulers.isHidden = true
        rulers.onChange = { [weak self] in self?.rulersChanged() }
        if isSuggested { rulers.onPlateChosen = { [weak self] in self?.plateChosen() } }
        rulers.onTypingBegan = { [weak self] in self?.pendingSave?.cancel() }
        rulers.onTypingEnded = { [weak self] in
            guard let self, self.pendingSave != nil else { return }
            self.rulersChanged()
        }
        rulers.onScrubEnded = { [weak self] in
            guard let self, self.pendingSave != nil else { return }
            self.rulersChanged()
        }
        rulers.translatesAutoresizingMaskIntoConstraints = false
        rulersClip.clipsToBounds = true
        rulersClip.translatesAutoresizingMaskIntoConstraints = false
        rulersClip.addSubview(rulers)
        header.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rulersClip)
        addSubview(header)
        noteView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(noteView)
        header.addInteraction(UIContextMenuInteraction(delegate: self))
        // Hold anywhere for the menu; move while holding to drag, the standard iOS way.
        let drag = UIDragInteraction(delegate: self)
        drag.isEnabled = true
        header.addInteraction(drag)
        setUpSwipeActions()

        collapsedConstraint = rulersClip.heightAnchor.constraint(equalToConstant: 0)
        expandedConstraint = rulersClip.bottomAnchor.constraint(equalTo: rulers.bottomAnchor)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            headerLeading!,
            headerTrailing!,
            header.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.headerHeight),
            rulersClip.topAnchor.constraint(equalTo: header.bottomAnchor),
            rulersClip.leadingAnchor.constraint(equalTo: leadingAnchor),
            rulersClip.trailingAnchor.constraint(equalTo: trailingAnchor),
            noteView.topAnchor.constraint(equalTo: rulersClip.bottomAnchor),
            noteView.leadingAnchor.constraint(equalTo: leadingAnchor),
            noteView.trailingAnchor.constraint(equalTo: trailingAnchor),
            noteView.bottomAnchor.constraint(equalTo: bottomAnchor),
            collapsedConstraint,
            // Pinned to the top only: the clip grows over cards already at full size.
            rulers.topAnchor.constraint(equalTo: rulersClip.topAnchor, constant: Self.rulerGap),
            rulers.leadingAnchor.constraint(equalTo: rulersClip.leadingAnchor),
            rulers.trailingAnchor.constraint(equalTo: rulersClip.trailingAnchor),
            headerBackground.topAnchor.constraint(equalTo: header.topAnchor),
            headerBackground.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headerBackground.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            headerBackground.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            beam.topAnchor.constraint(equalTo: header.topAnchor),
            beam.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            beam.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            beam.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -8),
            valueRow.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            valueRow.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            icon.widthAnchor.constraint(equalToConstant: 40),
            icon.heightAnchor.constraint(equalToConstant: 40),
            recordBadge.heightAnchor.constraint(equalToConstant: 44),
            copyButton.widthAnchor.constraint(equalToConstant: 44),
            copyButton.heightAnchor.constraint(equalToConstant: 44),
            removeButton.widthAnchor.constraint(equalToConstant: 44),
            removeButton.heightAnchor.constraint(equalToConstant: 44),
        ])
        compactHeaderConstraints = [
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),
            row.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ]
        stackedHeaderConstraints = [
            row.topAnchor.constraint(equalTo: header.topAnchor, constant: 10),
            valueRow.topAnchor.constraint(equalTo: row.bottomAnchor),
            valueRow.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -10),
        ]
        applyRole()
        updateTypography()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: SetRowView, _) in
            row.updateTypography()
        }
    }

    private func updateTypography() {
        clearNudge()
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        NSLayoutConstraint.deactivate(stacked ? compactHeaderConstraints : stackedHeaderConstraints)
        if stacked != (summary.superview === valueRow) {
            for (index, view) in [summary as UIView, otherSummary].enumerated() {
                view.removeFromSuperview()
                if stacked {
                    valueRow.addArrangedSubview(view)
                } else {
                    headerRow.insertArrangedSubview(view, at: index + 2)
                }
            }
        }
        NSLayoutConstraint.activate(stacked ? stackedHeaderConstraints : compactHeaderConstraints)
        titleLabel.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .rounded(18, .semibold), compatibleWith: traitCollection)
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.8
        let metrics = UIFontMetrics(forTextStyle: .subheadline)
        let valueFont = metrics.scaledFont(for: Self.valueFont, compatibleWith: traitCollection)
        let textFont = metrics.scaledFont(for: Self.textFont, compatibleWith: traitCollection)
        [repsPill, weightPill].forEach { pill in
            pill.font = valueFont
            pill.adjustsFontSizeToFitWidth = true
            pill.minimumScaleFactor = 0.8
            resizePill(pill, for: pillDrafts[ObjectIdentifier(pill)] ?? pill.text ?? "")
        }
        [atLabel, unitLabel].forEach { $0.font = textFont }
        [atLabel, unitLabel].forEach { $0.setContentCompressionResistancePriority(.required, for: .horizontal) }
        valueHeights.forEach { $0.constant = max(34, ceil(valueFont.lineHeight) + 4) }
        inputHeights.forEach { $0.constant = max(44, ceil(valueFont.lineHeight) + 8) }
        otherSummary.numberOfLines = stacked ? 0 : 1
        refreshSummary()
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Fresh values from the store. Ignored while an edit is waiting to save
    /// or a pill is being scrubbed: a quick second scrub starts before its
    /// first step holds the save, and a late echo of the last save would
    /// otherwise jump the pill back under the finger.
    func update(set: HistorySet, number: Int) {
        self.number = number
        rulers.setNumber = number
        if scrubbers.contains(where: \.isScrubbing) {
            // Applied when the scrub ends, unless it made an edit to save.
            deferredStoreSet = set
            refreshSummary()
            return
        }
        deferredStoreSet = nil
        guard pendingSave == nil, set != self.set else {
            refreshSummary()
            return
        }
        self.set = set
        hasUnacceptedEdit = false
        if isExpanded {
            rulers.set(weight: set.weight, reps: Int(set.reps.rounded()), notify: false)
        }
        refreshSummary()
    }

    /// A plate load chosen on a suggested set changes its weight only; the check still accepts it.
    private func plateChosen() {
        set.reps = Double(rulers.reps)
        set.weight = rulers.weight
        hasUnacceptedEdit = true
        refreshSummary()
    }

    /// The note on screen, nil when there is none.
    var note: String? { noteView.note }

    /// How a stored note shows: trimmed, and nil when blank.
    static func shownNote(_ note: String?) -> String? {
        let text = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    /// The set's note, shown under the row. Suggested rows have none.
    func setNote(_ note: String?) {
        let shown = isSuggested ? nil : Self.shownNote(note)
        guard shown != noteView.note else { return }
        noteView.setNote(shown)
        updateSwipeNoteButton()
        if (header.accessibilityCustomActions?.count ?? 0) >= 3 {
            header.accessibilityCustomActions?[1].name = noteView.note == nil ? AppLanguage.text("Add note") : AppLanguage.text("Edit note")
        }
    }

    /// The row as an image and its frame in the window, for the dissolve.
    func dissolveSnapshot() -> (image: UIImage, frame: CGRect)? {
        guard let window, bounds.width > 0 else { return nil }
        let renderer = UIGraphicsImageRenderer(bounds: bounds)
        let image = renderer.image { _ in drawHierarchy(in: bounds, afterScreenUpdates: false) }
        return (image, convert(bounds, to: window))
    }

    /// Plays the suggestion's border light again, e.g. for a new suggestion.
    func flashSuggestion() {
        guard isSuggested else { return }
        beam.flash()
    }

    /// Shows or hides the trophy. It pops in when a set becomes a record.
    func setRecord(_ record: Bool, animated: Bool) {
        let record = record && !isSuggested && isStrength
        guard record != isRecord else { return }
        isRecord = record
        recordBadge.isHidden = !record
        refreshSummary()
        guard record, animated, window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        recordBadge.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
        recordBadge.alpha = 0
        UIView.animate(springDuration: 0.45, bounce: 0.4) {
            self.recordBadge.transform = .identity
            self.recordBadge.alpha = 1
        }
    }

    func setHistory(_ history: [HistorySession]) {
        rulers.setHistory(history)
    }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        guard isStrength, expanded != isExpanded else { return }
        rulers.endEditing()
        isExpanded = expanded
        if expanded {
            rulers.set(weight: set.weight, reps: max(1, Int(set.reps.rounded())), notify: false)
        } else {
            flushSave()
        }
        // Lay the rulers out at full size before the clip starts to open.
        if expanded {
            rulers.isHidden = false
            UIView.performWithoutAnimation { layoutIfNeeded() }
        }
        let bottom = expanded ? Self.innerRadius : Self.outerRadius
        let changes = {
            if expanded {
                self.collapsedConstraint.isActive = false
                self.expandedConstraint.isActive = true
            } else {
                self.expandedConstraint.isActive = false
                self.collapsedConstraint.isActive = true
            }
            if expanded { self.rulers.alpha = 1 }
            if !self.isSuggested {
                // Just short of a half turn, so it always turns the same way.
                self.icon.transform = expanded ? CGAffineTransform(rotationAngle: .pi * 0.999) : .identity
            }
            // The header keeps its outer corners on top and meets the rulers
            // with the same tight seam the rulers use between themselves.
            self.headerBackground.radii = (Self.outerRadius, bottom)
            self.beam.radii = (Self.outerRadius, bottom)
        }
        // SGym's matched values: "6 @" and "75 lb" ride between the header
        // summary and their ruler cards while the rulers open or close under
        // them; "Set 1" crossfades in place. Snapshots keep this cheap.
        let motion = (animated || UIView.inheritedAnimationDuration > 0) && !UIAccessibility.isReduceMotionEnabled
        endTravel()
        // The tap's press shrink would skew every measurement by 2% and the
        // values would land off target, so measure unpressed.
        header.layer.removeAllAnimations()
        UIView.performWithoutAnimation {
            header.transform = .identity
            header.alpha = 1
            header.layoutIfNeeded()
        }
        let cards = rulers.valueViews
        let pairs: [(from: UIView, to: UIView)] = expanded
            ? [(repsPillSurface, cards.reps), (weightPillSurface, cards.weight), (unitLabel, rulers.weightUnitView)]
            : [(cards.reps, repsPillSurface), (cards.weight, weightPillSurface), (rulers.weightUnitView, unitLabel)]
        let sources = motion ? pairs.compactMap { pair -> (copy: UIView, frame: CGRect, from: UIView, target: UIView)? in
            guard !pair.from.isHidden, pair.from.window != nil,
                  let copy = travelCopy(of: pair.from) else { return nil }
            return (copy, pair.from.convert(pair.from.bounds, to: self), pair.from, pair.to)
        } : []
        // What leaves the header without travelling ("Set 1", or the trophy)
        // fades out as a snapshot, since the header row is not crossfaded.
        let leaving: [UIView] = expanded ? (summary.isHidden ? [] : [recordBadge]) : [titleLabel]
        let leavingCopies = motion ? leaving.compactMap { view -> UIView? in
            guard !view.isHidden, view.window != nil, let copy = view.snapshotView(afterScreenUpdates: false) else { return nil }
            // Placed outside the page animation, or it would fly in from the corner.
            UIView.performWithoutAnimation { copy.frame = view.convert(view.bounds, to: self) }
            return copy
        } : []
        /// Where "@" sits after the reps pill in the header.
        func atOffset() -> CGPoint {
            let at = atLabel.convert(atLabel.bounds, to: self), reps = repsPill.convert(repsPill.bounds, to: self)
            return CGPoint(x: at.minX - reps.minX, y: at.midY - reps.midY)
        }
        let expandingAtOffset = expanded ? atOffset() : .zero
        UIView.performWithoutAnimation {
            refreshSummary()
            header.layoutIfNeeded()
            summary.layoutIfNeeded()
        }
        // The reps value leads; "lb" may sit out while the increments show.
        if sources.count >= 2, sources[0].target === pairs[0].to {
            let offset = expanded ? expandingAtOffset : atOffset()
            // A fresh "@" rides on the reps value and fades, since the
            // cards have none.
            let at = UILabel()
            at.text = atLabel.text
            at.font = atLabel.font
            at.textColor = atLabel.textColor
            at.sizeToFit()
            func atCenter(followingRepsAt frame: CGRect) -> CGPoint {
                CGPoint(x: frame.minX + offset.x + at.bounds.width / 2, y: frame.midY + offset.y)
            }
            let reps = sources[0]
            let repsLanding = travelFrame(of: reps.target, size: reps.frame.size)
            UIView.performWithoutAnimation {
                for source in sources {
                    source.copy.frame = source.frame
                    addSubview(source.copy)
                    // Only the copy shows the value on its way; the original
                    // left behind would read as a second, offset value.
                    source.from.alpha = 0
                    source.target.alpha = 0
                    travelers.append(source.copy)
                    travelHidden.append(contentsOf: [source.from, source.target])
                }
                at.center = atCenter(followingRepsAt: reps.frame)
                at.alpha = expanded ? 1 : 0
                addSubview(at)
                travelers.append(at)
                if !expanded {
                    atLabel.alpha = 0
                    travelHidden.append(atLabel)
                }
            }
            let move = {
                for source in sources {
                    let isPill = Self.pillFill(of: source.target) != nil
                    let frame = self.travelFrame(of: source.target, size: isPill ? source.target.bounds.size : source.frame.size)
                    if let fill = Self.pillFill(of: source.target) {
                        // The pill takes the target's exact size and fill; the
                        // number stays centred in it, as it is at both ends.
                        source.copy.frame = frame
                        source.copy.backgroundColor = fill
                    } else {
                        source.copy.center = CGPoint(x: frame.midX, y: frame.midY)
                    }
                }
                at.center = atCenter(followingRepsAt: repsLanding)
                at.alpha = expanded ? 0 : 1
            }
            if animated {
                Self.animate(move) { [weak self] in
                    guard let self, self.travelers.contains(where: { $0 === at }) else { return }
                    self.endTravel()
                }
            } else {
                // Inside the controller's page animation: same timing.
                move()
                DispatchQueue.main.asyncAfter(deadline: .now() + UIView.inheritedAnimationDuration) { [weak self] in
                    guard let self, self.travelers.contains(where: { $0 === at }) else { return }
                    self.endTravel()
                }
            }
        }
        // Nested in the controller's page animation, these keep their own
        // timing instead of inheriting its 0.24 s.
        let ownTiming: UIView.AnimationOptions = [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction,
                                                  .overrideInheritedDuration, .overrideInheritedCurve]
        if motion, !travelers.isEmpty {
            // The values travel, so only "Set 1" and the trophy fade. A
            // crossfade of the whole header row would leave a fading ghost
            // of the old values in place while their copies move away.
            UIView.performWithoutAnimation {
                for copy in leavingCopies {
                    addSubview(copy)
                    travelers.append(copy)
                }
            }
            UIView.animate(withDuration: 0.18, delay: 0, options: ownTiming) {
                leavingCopies.forEach { $0.alpha = 0 }
            }
            // A layer fade: the header stack resets the alpha of a view it
            // just unhid during the page's layout, so an alpha fade is lost.
            for view in (expanded ? [titleLabel] : [recordBadge]) where !view.isHidden {
                let fadeIn = CABasicAnimation(keyPath: "opacity")
                fadeIn.fromValue = 0
                fadeIn.toValue = 1
                fadeIn.duration = 0.18
                fadeIn.timingFunction = CAMediaTimingFunction(name: .easeOut)
                view.layer.add(fadeIn, forKey: "appear")
            }
        } else if animated || UIView.inheritedAnimationDuration > 0 {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = motion ? 0.18 : Self.reducedMotionFade
            headerRow.layer.add(fade, forKey: "swap")
        }
        // Collapsing fades the rulers out early, before the clip closes over
        // them, so no ruler content is left behind the shrinking edge.
        if motion, !expanded {
            UIView.animate(withDuration: 0.12, delay: 0, options: ownTiming) {
                self.rulers.alpha = 0
            }
        }
        // Collapsing waits to hide the rulers until the clip has closed.
        let finish = { [weak self] in
            guard let self, !self.isExpanded else { return }
            self.rulers.alpha = 0
            self.rulers.isHidden = true
        }
        if animated, motion {
            superview?.layoutIfNeeded()
            Self.animate {
                changes()
                self.superview?.layoutIfNeeded()
            } completion: { finish() }
        } else if UIView.inheritedAnimationDuration > 0 {
            // The controller animates the whole page around this change.
            changes()
            DispatchQueue.main.asyncAfter(deadline: .now() + UIView.inheritedAnimationDuration) { finish() }
        } else {
            changes()
            finish()
            if animated {
                // Reduce Motion: a short crossfade instead of the reveal.
                let fade = CATransition()
                fade.type = .fade
                fade.duration = Self.reducedMotionFade
                layer.add(fade, forKey: "reducedMotion")
            }
        }
    }

    /// Where a travelling value lands, in this view. The rulers never move
    /// inside the row (only their clip grows), so their final spot is known
    /// now. Leading edges align, so a wider pill does not shift the number.
    private func travelFrame(of target: UIView, size: CGSize) -> CGRect {
        let frame: CGRect
        if target.isDescendant(of: rulers) {
            frame = target.convert(target.bounds, to: rulers)
                .offsetBy(dx: rulersClip.frame.minX + rulers.frame.minX, dy: header.frame.maxY + Self.rulerGap)
        } else {
            frame = target.convert(target.bounds, to: self)
        }
        return CGRect(x: frame.minX, y: frame.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// The fill of a value pill: the header's reps or weight surface, or a
    /// ruler card's value button. Nil for plain labels such as "lb".
    private static func pillFill(of view: UIView) -> UIColor? {
        if let button = view as? UIButton { return button.configuration?.background.backgroundColor }
        if view is UILabel { return nil }
        return view.backgroundColor
    }

    /// A travelling copy of a value. A pill travels as a live fill with only
    /// its number as a snapshot, so the fill can grow or shrink to the other
    /// pill's size (the header's and the card's insets differ) while the
    /// number stays centred, and both ends line up without a jump.
    private func travelCopy(of view: UIView) -> UIView? {
        guard let fill = Self.pillFill(of: view) else { return view.snapshotView(afterScreenUpdates: false) }
        let text: UIView? = if let button = view as? UIButton { button.titleLabel }
            else { view === repsPillSurface ? repsPill : view === weightPillSurface ? weightPill : nil }
        guard let text, let number = text.snapshotView(afterScreenUpdates: false) else {
            return view.snapshotView(afterScreenUpdates: false)
        }
        let pill = UIView(frame: CGRect(origin: .zero, size: view.bounds.size))
        // Built outside the page animation this may be called in, so the
        // number starts in place rather than growing from the corner.
        UIView.performWithoutAnimation {
            pill.backgroundColor = fill
            pill.layer.cornerRadius = 12
            pill.layer.cornerCurve = .continuous
            number.frame = text.convert(text.bounds, to: view)
            // Keep the number where it sits relative to the pill's centre.
            number.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
            pill.addSubview(number)
        }
        return pill
    }

    private func endTravel() {
        travelers.forEach { $0.removeFromSuperview() }
        travelHidden.forEach { $0.alpha = 1 }
        travelers = []
        travelHidden = []
    }

    /// Set editor timing, shared with the controller so the page and the row
    /// move as one: a responsive ease-out with no bounce.
    static let expandDuration: TimeInterval = 0.24
    static let reducedMotionFade: TimeInterval = 0.15

    static func animate(_ changes: @escaping () -> Void, completion: (() -> Void)? = nil) {
        UIView.animate(withDuration: expandDuration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction],
                       animations: changes) { _ in completion?() }
    }

    private func applyRole() {
        let symbolSize = UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)
        icon.image = UIImage(systemName: isSuggested ? "sparkle" : "chevron.down", withConfiguration: symbolSize)
        icon.tintColor = isSuggested ? Self.suggestedTint : .label
        icon.transform = !isSuggested && isExpanded ? CGAffineTransform(rotationAngle: .pi) : .identity
        let actionSize = UIImage.SymbolConfiguration(pointSize: 16, weight: isSuggested ? .bold : .medium)
        copyButton.setImage(UIImage(systemName: isSuggested ? "checkmark" : "square.fill.on.square"), for: .normal)
        removeButton.setImage(UIImage(systemName: isSuggested ? "xmark" : "delete.left.fill"), for: .normal)
        copyButton.setPreferredSymbolConfiguration(actionSize, forImageIn: .normal)
        removeButton.setPreferredSymbolConfiguration(actionSize, forImageIn: .normal)
        beam.isHidden = !isSuggested
        rulers.accent = isSuggested ? Self.suggestedTint : nil
        let color = valueColor
        for pill in [repsPill, weightPill] {
            pill.textColor = color
        }
        repsPillSurface.backgroundColor = color.withAlphaComponent(0.1)
        weightPillSurface.backgroundColor = color.withAlphaComponent(0.1)
    }

    private func press(_ pressed: Bool) {
        let reduce = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: pressed ? 0.08 : 0.24, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.header.transform = pressed && !reduce ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
            self.header.alpha = pressed ? 0.85 : 1
        }
    }

    private func beginTyping(_ value: RulerSetComposer.Value) {
        guard isStrength else { return }
        clearNudge()
        if !rulers.isTyping {
            rulers.set(weight: set.weight, reps: max(1, Int(set.reps.rounded())), notify: false, feedback: false)
        }
        // Focus synchronously with the tap; no second tap or animation delay.
        let pill = value == .reps ? repsPill : weightPill
        rulers.beginTyping(value, replacing: isExpanded ? nil : pill) { [weak self, weak pill] text in
            guard let self, let pill else { return }
            self.pillDrafts[ObjectIdentifier(pill)] = text
            self.resizePill(pill, for: text ?? pill.text ?? "")
        }
    }

    private func headerTapped() {
        if isSwipeRevealed {
            closeSwipe()
            return
        }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        if isStrength {
            if let onExpansionRequested {
                onExpansionRequested(!isExpanded)
            } else {
                setExpanded(!isExpanded, animated: true)
            }
        } else {
            onEditOther?()
        }
    }

    private func rulersChanged() {
        set.reps = Double(rulers.reps)
        set.weight = rulers.weight
        refreshSummary()
        // On a suggested row, the settled edit accepts the suggestion.
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushSave() }
        pendingSave = work
        // A finger still on a ruler saves when it lifts, however long it
        // pauses, so a suggested set is accepted once.
        guard !rulers.isTyping, !rulers.isScrubbing else { return }
        // Wait for the ruler to settle so a scrub saves once.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    /// A drag on a pill changes the value live and saves once the finger lifts.
    private func scrubbed(_ value: RulerSetComposer.Value, to displayed: Double, isQuietNudge: Bool) {
        if value == .reps {
            set.reps = displayed.rounded()
        } else {
            set.weight = WeightUnit.current.pounds(fromDisplayed: displayed)
        }
        holdSave()
        refreshSummary(rolling: isQuietNudge ? value : nil)
    }

    /// Keeps an edit waiting with no timer, so fresh store values can't jump
    /// the pill back mid-drag.
    private func holdSave() {
        pendingSave?.cancel()
        pendingSave = DispatchWorkItem { [weak self] in self?.flushSave() }
    }

    private func scrubEnded() {
        if let deferred = deferredStoreSet {
            deferredStoreSet = nil
            if pendingSave == nil { update(set: deferred, number: number) }
        }
        if nudge != nil {
            let cleanup = DispatchWorkItem { [weak self] in self?.clearNudge() }
            nudgeCleanup = cleanup
            // Kept a moment so a quick next scrub on the same pill reuses
            // the digits instead of building them again under the finger.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: cleanup)
        }
        guard let work = pendingSave else { return }
        // One save once the pill has settled back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    /// Commits any active typing before copying or accepting so the latest
    /// edited number is used and no stale autosave fires on the next suggestion.
    private func triggerDuplicate() {
        rulers.endEditing()
        flushBeforeDuplicate()
        onDuplicate?()
    }

    private func triggerRemove() {
        rulers.endEditing()
        pendingSave?.cancel()
        pendingSave = nil
        onRemove?()
    }

    /// Commits any active keyboard edit and clears any pending autosave so
    /// advancing to the next suggestion updates this row in place.
    func prepareForNextSuggestion() {
        rulers.endEditing()
        pendingSave?.cancel()
        pendingSave = nil
        deferredStoreSet = nil
        hasUnacceptedEdit = false
    }

    /// Accept already logs a suggestion with its edited values, so it must
    /// not save the waiting edit first and log it twice.
    private func flushBeforeDuplicate() {
        if isSuggested {
            pendingSave?.cancel()
            pendingSave = nil
        } else {
            flushSave()
        }
    }

    /// Saves now if an edit is waiting.
    func flushSave() {
        guard let pending = pendingSave else { return }
        pending.cancel()
        pendingSave = nil
        onSave?(set.reps, set.weight)
    }

    /// The number each pill shows, to tell which way it changed.
    private var shownValues: [ObjectIdentifier: Double] = [:]

    /// Mount the lab's digit transition at gesture start so it has the old value before the first step.
    private func prepareNudge(on pill: PaddedLabel, number: Double) {
        nudgeCleanup?.cancel()
        guard nudge?.pill !== pill else { return }
        clearNudge()
        guard let text = pill.text, let font = pill.font else { return }
        let digits = NudgeNumber(text: text, value: number)
        let color = valueColor
        let view = UIHostingConfiguration {
            NudgeNumber.Content(number: digits, font: font, color: color)
        }
        .margins(.all, 0)
        .makeContentView()
        view.frame = pill.bounds.inset(by: pill.insets)
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.alpha = 0
        pill.addSubview(view)
        view.layoutIfNeeded()
        nudge = (pill, view, digits)
    }

    private func clearNudge() {
        nudgeCleanup?.cancel()
        nudgeCleanup = nil
        guard let nudge else { return }
        nudge.view.removeFromSuperview()
        nudge.pill.textColor = valueColor
        self.nudge = nil
    }

    /// Animate quick nudges and refreshed suggestions.
    private func setValue(_ text: String, number: Double, on pill: PaddedLabel, rollNudge: Bool) {
        let id = ObjectIdentifier(pill)
        let previous = shownValues[id]
        shownValues[id] = number
        guard pill.text != text else { return }
        defer {
            pill.text = text
            resizePill(pill, for: pillDrafts[id] ?? text)
        }
        if rollNudge, let nudge, nudge.pill === pill {
            pill.layer.removeAnimation(forKey: "roll")
            pill.textColor = .clear
            nudge.view.alpha = 1
            nudge.number.update(text: text, value: number)
            return
        }
        if nudge?.pill === pill { clearNudge() }
        let rollSuggestion = isSuggested && !scrubbers.contains(where: \.isScrubbing)
        guard rollSuggestion, let previous, previous != number, pill.window != nil,
              !pill.isHidden, !summary.isHidden else {
            pill.layer.removeAnimation(forKey: "roll")
            return
        }
        let roll = CATransition()
        if UIAccessibility.isReduceMotionEnabled {
            roll.type = .fade
            roll.duration = Self.reducedMotionFade
        } else {
            roll.type = .push
            roll.subtype = number > previous ? .fromTop : .fromBottom
            roll.duration = 0.28
            roll.timingFunction = CAMediaTimingFunction(name: .easeOut)
        }
        pill.layer.add(roll, forKey: "roll")
    }

    private func resizePill(_ pill: PaddedLabel, for text: String) {
        let width = pill === repsPill ? repsPillWidth : weightPillWidth
        let digits = text.isEmpty ? "0" : text
        let textWidth = (digits as NSString).size(withAttributes: [.font: pill.font ?? Self.valueFont]).width
        let target = ceil(textWidth + pill.insets.left + pill.insets.right)
        guard width.constant != target else { return }

        guard window != nil, !summary.isHidden, pill.bounds.width > 0,
              UIView.inheritedAnimationDuration == 0, !UIAccessibility.isReduceMotionEnabled else {
            width.constant = target
            return
        }
        width.constant = target
        UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
            self.header.layoutIfNeeded()
        }
    }

    @objc private func weightUnitChanged() {
        unitLabel.text = WeightUnit.current.rawValue
        refreshSummary()
    }

    private func refreshSummary(rolling value: RulerSetComposer.Value? = nil) {
        titleLabel.text = "Set \(number)"
        titleLabel.isHidden = !isExpanded
        summary.isHidden = isExpanded || !isStrength
        otherSummary.isHidden = isExpanded || isStrength
        valueRow.isHidden = isExpanded || summary.superview !== valueRow
        let values = SetSummary([set.summarySet])
        if isStrength {
            setValue("\(Int(set.reps.rounded()))", number: set.reps, on: repsPill, rollNudge: value == .reps)
            setValue(WeightUnit.value(set.weight), number: WeightUnit.current.display(pounds: set.weight), on: weightPill,
                     rollNudge: value == .weight)
        } else {
            otherSummary.attributedText = values.attributedText(font: repsPill.font ?? Self.valueFont, color: valueColor)
        }
        header.accessibilityLabel = isSuggested ? "Suggested set, \(values.accessibilityLabel)"
            : "Set \(number), \(values.accessibilityLabel)\(isRecord ? ", personal record" : "")"
        header.accessibilityValue = isStrength ? (isExpanded ? AppLanguage.text("Expanded") : AppLanguage.text("Collapsed")) : nil
        repsInput.accessibilityValue = "\(Int(set.reps.rounded()))"
        weightInput.accessibilityValue = WeightUnit.text(set.weight)
        header.accessibilityHint = isStrength ? (isExpanded ? AppLanguage.text("Collapse the set editor") : AppLanguage.text("Edit with the rulers")) : AppLanguage.text("Edit this set")
        copyButton.accessibilityLabel = isSuggested ? AppLanguage.text("Accept suggested set") : "Copy set \(number)"
        removeButton.accessibilityLabel = isSuggested ? AppLanguage.text("Dismiss suggested set") : "Remove set \(number)"
        header.accessibilityCustomActions?.first?.name = isSuggested ? AppLanguage.text("Accept suggested set") : AppLanguage.text("Copy set")
        header.accessibilityCustomActions?.last?.name = isSuggested ? AppLanguage.text("Dismiss suggested set") : AppLanguage.text("Remove set")
    }
}

@Observable
private final class NudgeNumber {
    private var display: (text: String, value: Double)

    init(text: String, value: Double) {
        display = (text, value)
    }

    func update(text: String, value: Double) {
        display = (text, value)
    }

    struct Content: View {
        let number: NudgeNumber
        let font: UIFont
        let color: UIColor

        var body: some View {
            AnimatedNumber(text: number.display.text, value: number.display.value, font: Font(font),
                           color: Color(uiColor: color), style: .roll)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// A filled shape with one corner radius on top and another on the bottom,
/// like SwiftUI's `UnevenRoundedRectangle`. Size and radius changes made
/// inside a UIView animation morph the shape with that animation's timing.
final class UnevenRoundedView: UIView {
    var fillColor: UIColor = .white {
        didSet { shape.fillColor = fillColor.resolvedColor(with: traitCollection).cgColor }
    }
    var radii: (top: CGFloat, bottom: CGFloat) = (0, 0) {
        didSet { setNeedsLayout() }
    }
    private let shape = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(shape)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.shape.fillColor = self.fillColor.resolvedColor(with: self.traitCollection).cgColor
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = Self.path(in: bounds, top: radii.top, bottom: radii.bottom)
        let animation = inheritedAnimation(forKey: "path")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.frame = bounds
        shape.setPath(path, animation: animation)
        CATransaction.commit()
    }

    /// One closed outline with iOS's continuous ("squircle") corners, so it
    /// matches `cornerCurve = .continuous` cards such as Add set. Every size
    /// and radius gives the same elements, so it morphs cleanly and strokes
    /// without seams.
    static func path(in rect: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
        let w = rect.width, h = rect.height
        let top = max(0.01, min(top, w / 2, h - min(bottom, h / 2)))
        let bottom = max(0.01, min(bottom, w / 2, h - top))
        // Like UIKit, fall back toward a circular corner when an edge is too
        // short for the full continuous curve.
        func smoothing(_ edge: CGFloat, _ radii: CGFloat) -> CGFloat {
            min(1, max(0, (edge / radii - 1) / (continuousExtent - 1)))
        }
        let vertical = smoothing(h, top + bottom)
        let topSmoothing = min(vertical, smoothing(w, top * 2))
        let bottomSmoothing = min(vertical, smoothing(w, bottom * 2))

        let path = CGMutablePath()
        // Corners run clockwise from the top-left. `back` points along the
        // edge arriving at the corner (reversed), `ahead` along the next one.
        let corners: [(corner: CGPoint, back: CGVector, ahead: CGVector, radius: CGFloat, smoothing: CGFloat)] = [
            (CGPoint(x: rect.maxX, y: rect.minY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1), top, topSmoothing),
            (CGPoint(x: rect.maxX, y: rect.maxY), CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0), bottom, bottomSmoothing),
            (CGPoint(x: rect.minX, y: rect.maxY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1), bottom, bottomSmoothing),
            (CGPoint(x: rect.minX, y: rect.minY), CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0), top, topSmoothing),
        ]
        for (index, c) in corners.enumerated() {
            let points = cornerPoints(smoothing: c.smoothing).map { offset in
                CGPoint(x: c.corner.x + c.radius * (offset.x * c.back.dx + offset.y * c.ahead.dx),
                        y: c.corner.y + c.radius * (offset.x * c.back.dy + offset.y * c.ahead.dy))
            }
            if index == 0 { path.move(to: points[0]) } else { path.addLine(to: points[0]) }
            path.addCurve(to: points[3], control1: points[1], control2: points[2])
            path.addCurve(to: points[6], control1: points[4], control2: points[5])
            path.addCurve(to: points[9], control1: points[7], control2: points[8])
        }
        path.closeSubpath()
        return path
    }

    /// How far UIKit's continuous corner reaches along each edge, in radii.
    private static let continuousExtent: CGFloat = 1.528665

    /// UIKit's continuous corner, measured from `UIBezierPath(roundedRect:cornerRadius:)`:
    /// (distance back along the arriving edge, distance along the next edge), in radii.
    private static let continuousCorner: [CGPoint] = [
        CGPoint(x: 1.528665, y: 0), CGPoint(x: 1.088493, y: 0), CGPoint(x: 0.868407, y: 0),
        CGPoint(x: 0.631494, y: 0.074911), CGPoint(x: 0.372824, y: 0.169060), CGPoint(x: 0.169060, y: 0.372824),
        CGPoint(x: 0.074911, y: 0.631494), CGPoint(x: 0, y: 0.868407), CGPoint(x: 0, y: 1.088493),
        CGPoint(x: 0, y: 1.528665),
    ]

    /// A circular quarter turn in the same three-curve layout.
    private static let circularCorner: [CGPoint] = {
        func point(_ angle: CGFloat) -> CGPoint { CGPoint(x: 1 - sin(angle), y: 1 - cos(angle)) }
        func tangent(_ angle: CGFloat) -> CGPoint { CGPoint(x: -cos(angle), y: sin(angle)) }
        let stops: [CGFloat] = [0, .pi / 10, .pi * 0.4, .pi / 2]
        var points = [point(0)]
        for i in 0..<3 {
            let a = stops[i], b = stops[i + 1]
            let k = 4 / 3 * tan((b - a) / 4)
            let pa = point(a), pb = point(b), ta = tangent(a), tb = tangent(b)
            points.append(CGPoint(x: pa.x + k * ta.x, y: pa.y + k * ta.y))
            points.append(CGPoint(x: pb.x - k * tb.x, y: pb.y - k * tb.y))
            points.append(pb)
        }
        return points
    }()

    private static func cornerPoints(smoothing t: CGFloat) -> [CGPoint] {
        zip(circularCorner, continuousCorner).map { circle, smooth in
            CGPoint(x: circle.x + (smooth.x - circle.x) * t, y: circle.y + (smooth.y - circle.y) * t)
        }
    }
}

extension UIView {
    /// The animation UIKit would run for a property changed right now, retargeted
    /// to `keyPath`; nil outside an animation block. Spring blocks give a spring.
    func inheritedAnimation(forKey keyPath: String) -> CABasicAnimation? {
        guard let action = action(for: layer, forKey: "backgroundColor") as? CABasicAnimation,
              let copy = action.copy() as? CABasicAnimation else { return nil }
        copy.keyPath = keyPath
        return copy
    }
}

extension CAShapeLayer {
    /// Sets the path, morphing from what is on screen when `animation` is given.
    func setPath(_ newPath: CGPath, animation: CABasicAnimation?) {
        if let animation, let current = presentation()?.path ?? path, current != newPath {
            animation.fromValue = current
            animation.toValue = newPath
            add(animation, forKey: "path")
        }
        path = newPath
    }
}

/// Lets touches that miss its buttons reach the view behind it.
final class PassthroughStackView: UIStackView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard let hit else { return nil }
        // Accept the control itself or anything inside one (pill labels/surfaces).
        var view: UIView? = hit
        while let current = view, current !== self {
            if current is UIControl { return hit }
            view = current.superview
        }
        return nil
    }
}

// MARK: - Scrub hit area

extension SetRowView {
    /// The pills are small targets, so the whole header height from the chevron
    /// to just past the unit goes to the nearer input, split at the "@".
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if isUserInteractionEnabled, !isHidden, alpha > 0.01, let input = valueInput(at: point) { return input }
        return super.hitTest(point, with: event)
    }

    func valueInput(at point: CGPoint) -> UIControl? {
        guard isStrength, !isExpanded, !summary.isHidden, summary.alpha > 0.01, summary.window != nil else { return nil }
        let headerFrame = header.convert(header.bounds, to: self)
        let reps = repsInput.convert(repsInput.bounds, to: self)
        let weight = weightInput.convert(weightInput.bounds, to: self)
        let unit = unitLabel.convert(unitLabel.bounds, to: self)
        var left = reps.minX - 12
        if !icon.isHidden { left = max(left, icon.convert(icon.bounds, to: self).maxX) }
        var right = max(weight.maxX, unit.maxX) + 12
        for neighbor in [recordBadge, copyButton] as [UIView] where !neighbor.isHidden && neighbor.window != nil {
            right = min(right, neighbor.convert(neighbor.bounds, to: self).minX)
        }
        // Full header height in the one-line layout; a band around the values
        // when large text stacks them under the title.
        let band = reps.union(weight).insetBy(dx: 0, dy: -12).intersection(headerFrame)
        guard point.x >= left, point.x <= right, point.y >= band.minY, point.y <= band.maxY else { return nil }
        let split = atLabel.convert(atLabel.bounds, to: self).midX
        return point.x < split ? repsInput : weightInput
    }
}

// MARK: - Long-press menu

// MARK: - Swipe actions

extension SetRowView {
    private static let swipePill: CGFloat = 64
    private static let swipePillHeight: CGFloat = 52
    private static let swipeSpacing: CGFloat = 8

    private var showsSwipePlates: Bool { PlateEditor.supports(exerciseType) && isStrength }

    private var showsSwipeNote: Bool { onEditNote != nil && !isSuggested }

    /// A suggested set reveals only Plates; Dismiss is already on the row.
    private var swipeRevealWidth: CGFloat {
        let pills = CGFloat((isSuggested ? 0 : 1) + (showsSwipePlates ? 1 : 0) + (showsSwipeNote ? 1 : 0))
        return pills * Self.swipePill + (pills - 1) * Self.swipeSpacing + 10
    }

    fileprivate func updateSwipeNoteButton() {
        swipeNote.isHidden = !showsSwipeNote
        let hasNote = noteView.note != nil
        swipeNote.configuration?.image = UIImage(systemName: hasNote ? "text.bubble.fill" : "text.bubble")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        swipeNote.accessibilityLabel = AppLanguage.text(hasNote ? "Edit note" : "Add note")
    }

    /// Collapsed rows haven't loaded their rulers, which would open the calculator on the ruler default.
    fileprivate func showPlates() {
        if !isExpanded {
            rulers.set(weight: set.weight, reps: max(1, Int(set.reps.rounded())), notify: false, feedback: false)
        }
        rulers.showPlates()
    }

    private var swipeDeleteThreshold: CGFloat { max(swipeRevealWidth + 60, bounds.width * 0.55) }

    fileprivate func setUpSwipeActions() {
        headerLeading = header.leadingAnchor.constraint(equalTo: leadingAnchor)
        headerTrailing = header.trailingAnchor.constraint(equalTo: trailingAnchor)

        var trash = UIButton.Configuration.filled()
        trash.image = UIImage(systemName: "trash.fill")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        trash.baseBackgroundColor = .systemRed
        trash.baseForegroundColor = .white
        trash.cornerStyle = .capsule
        swipeTrash.configuration = trash
        swipeTrash.accessibilityLabel = AppLanguage.text("Remove Set")
        swipeTrash.addAction(UIAction { [weak self] _ in self?.swipeRemove() }, for: .touchUpInside)

        var plates = UIButton.Configuration.glassOrGray()
        plates.image = UIImage(named: "SetPlates")
        plates.baseForegroundColor = .label
        plates.cornerStyle = .capsule
        swipePlates.configuration = plates
        swipePlates.accessibilityLabel = AppLanguage.text("Plates")
        swipePlates.addAction(UIAction { [weak self] _ in
            self?.closeSwipe()
            self?.showPlates()
        }, for: .touchUpInside)

        var comment = UIButton.Configuration.glassOrGray()
        comment.baseForegroundColor = .label
        comment.cornerStyle = .capsule
        swipeNote.configuration = comment
        swipeNote.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self?.closeSwipe()
            self?.onEditNote?()
        }, for: .touchUpInside)
        updateSwipeNoteButton()

        swipeActions.axis = .horizontal
        swipeActions.spacing = Self.swipeSpacing
        swipeActions.alignment = .center
        swipeActions.alpha = 0
        swipeActions.translatesAutoresizingMaskIntoConstraints = false
        swipeActions.addArrangedSubview(swipeNote)
        swipeActions.addArrangedSubview(swipePlates)
        swipeActions.addArrangedSubview(swipeTrash)
        insertSubview(swipeActions, belowSubview: header)
        let trashWidth = swipeTrash.widthAnchor.constraint(equalToConstant: Self.swipePill)
        swipeTrashWidth = trashWidth
        NSLayoutConstraint.activate([
            trashWidth,
            swipeTrash.heightAnchor.constraint(equalToConstant: Self.swipePillHeight),
            swipePlates.widthAnchor.constraint(equalToConstant: Self.swipePill),
            swipePlates.heightAnchor.constraint(equalToConstant: Self.swipePillHeight),
            swipeNote.widthAnchor.constraint(equalToConstant: Self.swipePill),
            swipeNote.heightAnchor.constraint(equalToConstant: Self.swipePillHeight),
            swipeActions.trailingAnchor.constraint(equalTo: trailingAnchor),
            swipeActions.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(swiped(_:)))
        pan.delegate = self
        header.addGestureRecognizer(pan)
    }

    func closeSwipe(animated: Bool = true) {
        guard swipeOffset != 0 || swipeArmed else { return }
        swipeArmed = false
        setSwipeOffset(0, animated: animated)
    }

    private func swipeRemove() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        triggerRemove()
    }

    private func setSwipeOffset(_ value: CGFloat, animated: Bool) {
        swipeOffset = value
        swipePlates.isHidden = !showsSwipePlates
        swipeTrash.isHidden = isSuggested
        updateSwipeNoteButton()
        let apply = {
            self.headerLeading?.constant = value
            self.headerTrailing?.constant = value
            self.swipeTrashWidth?.constant = self.swipeArmed ? max(Self.swipePill, -value - 10) : Self.swipePill
            self.swipePlates.alpha = self.swipeArmed ? 0 : 1
            self.swipeNote.alpha = self.swipeArmed ? 0 : 1
            let progress = min(1, -value / self.swipeRevealWidth)
            self.swipeActions.alpha = progress
            self.swipeActions.transform = CGAffineTransform(scaleX: 0.6 + 0.4 * progress, y: 0.6 + 0.4 * progress)
            self.layoutIfNeeded()
        }
        if animated, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: apply)
        } else {
            apply()
        }
    }

    @objc private func swiped(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            swipeStart = swipeOffset
            swipeFeedback.prepare()
        case .changed:
            let raw = swipeStart + pan.translation(in: self).x
            // Follow the finger left; resist dragging right of rest.
            let value = raw > 0 ? raw * 0.2 : (isSuggested ? max(raw, -swipeRevealWidth) : raw)
            let armed = !isSuggested && -value >= swipeDeleteThreshold
            if armed != swipeArmed {
                swipeArmed = armed
                swipeFeedback.impactOccurred()
                setSwipeOffset(value, animated: true)
            } else {
                setSwipeOffset(value, animated: false)
            }
        case .ended, .cancelled:
            let velocity = pan.velocity(in: self).x
            if swipeArmed, pan.state == .ended, velocity < 300 {
                swipeArmed = false
                setSwipeOffset(0, animated: false)
                swipeRemove()
                return
            }
            swipeArmed = false
            let reveal = velocity < -300 || (velocity < 300 && swipeOffset < -swipeRevealWidth / 2)
            setSwipeOffset(reveal ? -swipeRevealWidth : 0, animated: true)
            if reveal { onSwipeReveal?() }
        default:
            break
        }
    }
}

extension SetRowView: UIGestureRecognizerDelegate {
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, pan.view === header else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        guard onRemove != nil, !rulers.isTyping, !isSuggested || showsSwipePlates else { return false }
        // The weight and reps values keep their own hold-and-drag scrub.
        if !isSwipeRevealed, valueInput(at: pan.location(in: self)) != nil { return false }
        let velocity = pan.velocity(in: self)
        guard abs(velocity.x) > abs(velocity.y) else { return false }
        // Closed rows open leftward only, so a right swipe still pages exercises.
        return isSwipeRevealed || velocity.x < 0
    }

    /// The exercise pager waits for a set's swipe, so swiping a set reveals its actions.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gestureRecognizer.view === header && other.view is UIScrollView && other is UIPanGestureRecognizer
    }
}

extension SetRowView: UIDragInteractionDelegate {
    /// Any part of the header lifts the row except the weight and reps values,
    /// which keep their own hold-to-scrub.
    func canBeginReorder(at point: CGPoint) -> Bool {
        allowsReordering && !isSuggested && !rulers.isTyping
            && header.bounds.contains(header.convert(point, from: self))
            && valueInput(at: point) == nil
    }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard onReorder != nil, canBeginReorder(at: session.location(in: self)) else { return [] }
        let item = UIDragItem(itemProvider: NSItemProvider())
        item.localObject = setId
        return [item]
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool {
        true
    }

    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: UIDragSession) -> UITargetedPreview? {
        menuPreview()
    }

    func dragInteraction(_ interaction: UIDragInteraction, previewForCancelling item: UIDragItem,
                         withDefault defaultPreview: UITargetedPreview) -> UITargetedPreview? {
        // Settle onto the row where it now sits in the list.
        menuPreview() ?? defaultPreview
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: UIDragSession) {
        onReorder?(.began, session)
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: UIDragSession, willEndWith operation: UIDropOperation) {
        onReorder?(.ended, session)
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: UIDragSession, didEndWith operation: UIDropOperation) {
        onReorder?(.finished, session)
    }
}

extension SetRowView: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: NSCopying
    ) -> UITargetedPreview? {
        menuPreview()
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: NSCopying
    ) -> UITargetedPreview? {
        menuPreview()
    }

    private func menuPreview() -> UITargetedPreview? {
        guard header.window != nil, !header.bounds.isEmpty else { return nil }
        let radii = headerBackground.radii
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(cgPath: UnevenRoundedView.path(
            in: header.bounds, top: radii.top, bottom: radii.bottom
        ))
        return UITargetedPreview(view: header, parameters: parameters)
    }

    /// SGym's per-set comment button lives here: Add Note, Copy and Remove.
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isSuggested else { return nil }
        if let host = interaction.view, valueInput(at: convert(location, from: host)) != nil {
            return nil
        }
        // Lift the row at its resting size so the pressed scale doesn't leave a second edge.
        header.layer.removeAllAnimations()
        UIView.performWithoutAnimation {
            header.transform = .identity
            header.alpha = 1
        }
        let hasNote = noteView.note != nil
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            let note = UIAction(
                title: hasNote ? AppLanguage.text("Edit Note") : AppLanguage.text("Add Note"),
                image: UIImage(systemName: hasNote ? "square.and.pencil" : "text.bubble")
            ) { _ in self?.onEditNote?() }
            let copy = UIAction(title: AppLanguage.text("Copy Set"), image: UIImage(systemName: "square.fill.on.square")) { _ in
                self?.triggerDuplicate()
            }
            let remove = UIAction(title: AppLanguage.text("Remove Set"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                self?.triggerRemove()
            }
            var actions: [UIMenuElement] = [note]
            if let self, PlateEditor.supports(self.exerciseType) {
                actions.append(UIAction(title: AppLanguage.text("Plates"), image: UIImage(named: "SetPlates")) { [weak self] _ in
                    self?.showPlates()
                })
            }
            actions.append(copy)
            if let moveUp = self?.moveUp {
                actions.append(UIAction(title: AppLanguage.text("Move up"), image: UIImage(systemName: "arrow.up")) { _ in _ = moveUp() })
            }
            if let moveDown = self?.moveDown {
                actions.append(UIAction(title: AppLanguage.text("Move down"), image: UIImage(systemName: "arrow.down")) { _ in _ = moveDown() })
            }
            actions.append(remove)
            return UIMenu(children: actions)
        }
    }
}
