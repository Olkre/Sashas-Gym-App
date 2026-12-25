// Reused from ios/FastGym/SetRowView.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// One set, ported from SGym's `SetRulerPicker`: a summary row
/// ("8 @ 135 lb" in value pills) with Copy and Remove, that expands into the
/// weight and reps rulers to edit the set in place.
///
/// A suggested row is SGym's draft: a sparkle, blue values, a light circling
/// its border, and Accept / Dismiss instead of Copy / Remove. Editing its
/// rulers accepts it with the edited values once they settle, as SGym does.
final class FWSetRowView: UIView {
    /// Saves edited values. Called after the rulers settle.
    var onSave: ((_ reps: Double, _ weight: Double) -> Void)?
    /// Copy, or Accept on a suggested row.
    var onDuplicate: (() -> Void)?
    /// Remove, or Dismiss on a suggested row.
    var onRemove: (() -> Void)?
    /// Strength rows expand; other kinds ask the controller to edit them.
    var onEditOther: (() -> Void)?
    var onExpansionRequested: ((Bool) -> Void)?
    /// Add or edit this set's note (SGym's set comment).
    var onEditNote: (() -> Void)? {
        didSet { noteView.onTap = onEditNote }
    }

    static let suggestedTint = UIColor.systemBlue

    let setId: String
    private(set) var set: FWHistorySet
    private var number: Int
    private(set) var isExpanded = false
    private(set) var isSuggested: Bool
    private var pendingSave: DispatchWorkItem?

    private let header = UIControl()
    private let headerBackground = FWUnevenRoundedView()
    private let beam = FWSuggestedBeamView()
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let summary = UIStackView()
    private let repsPill = FWPaddedLabel(insets: UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10))
    private let weightPill = FWPaddedLabel(insets: UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10))
    private let repsInput = UIControl()
    private let weightInput = UIControl()
    private let atLabel = UILabel()
    private let unitLabel = UILabel()
    private let otherSummary = UILabel()
    private let copyButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)
    private let rulers = FWRulerSetComposer()
    /// Clips the rulers while they reveal, so the cards keep their size and
    /// shape instead of being squashed by a collapsing stack.
    private let rulersClip = UIView()
    private let noteView = FWSetNoteView()
    private var headerRow: UIStackView!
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
    private var valueColor: UIColor { isSuggested ? Self.suggestedTint : .fwFitnessRulerAccent }

    private static let valueFont = UIFont.fwRoundedDigits(20, .semibold)
    private static let textFont = FWHistoryChartView.fwRounded(20, .semibold)

    init(setId: String, set: FWHistorySet, number: Int, suggested: Bool = false) {
        self.setId = setId
        self.set = set
        self.number = number
        self.isSuggested = suggested
        super.init(frame: .zero)
        clipsToBounds = true

        headerBackground.fillColor = .fwFitnessRulerBackground
        headerBackground.radii = (Self.outerRadius, Self.outerRadius)
        headerBackground.isUserInteractionEnabled = false
        headerBackground.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerBackground)
        beam.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(beam)

        icon.contentMode = .center
        titleLabel.font = FWHistoryChartView.fwRounded(18, .semibold)
        titleLabel.textColor = .label

        for pill in [repsPill, weightPill] {
            pill.font = Self.valueFont
            pill.textAlignment = .center
            pill.layer.cornerRadius = 12
            pill.layer.cornerCurve = .continuous
            pill.clipsToBounds = true
            pill.heightAnchor.constraint(equalToConstant: 34).isActive = true
        }
        atLabel.text = "@"
        unitLabel.text = "lb"
        for label in [atLabel, unitLabel] {
            label.font = Self.textFont
            label.textColor = .secondaryLabel
        }
        for (input, pill, value) in [(repsInput, repsPill, FWRulerSetComposer.Value.reps),
                                     (weightInput, weightPill, .weight)] {
            input.addSubview(pill)
            pill.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                pill.leadingAnchor.constraint(equalTo: input.leadingAnchor),
                pill.trailingAnchor.constraint(equalTo: input.trailingAnchor),
                pill.centerYAnchor.constraint(equalTo: input.centerYAnchor),
                input.heightAnchor.constraint(equalToConstant: 44),
            ])
            input.accessibilityLabel = value == .reps ? "Type reps" : "Type weight"
            input.accessibilityTraits = .button
            input.addAction(UIAction { [weak self] _ in self?.beginTyping(value) }, for: .touchUpInside)
        }
        summary.addArrangedSubview(repsInput)
        summary.addArrangedSubview(atLabel)
        summary.addArrangedSubview(weightInput)
        summary.addArrangedSubview(unitLabel)
        summary.axis = .horizontal
        summary.alignment = .center
        summary.spacing = 4
        summary.setCustomSpacing(6, after: weightInput)
        otherSummary.adjustsFontSizeToFitWidth = true
        otherSummary.minimumScaleFactor = 0.7

        copyButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            self.flushBeforeDuplicate()
            self.onDuplicate?()
        }, for: .touchUpInside)
        removeButton.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            self?.pendingSave?.cancel()
            self?.pendingSave = nil
            self?.onRemove?()
        }, for: .touchUpInside)
        for button in [copyButton, removeButton] {
            button.tintColor = .label
        }

        let row = FWPassthroughStackView(arrangedSubviews: [icon, titleLabel, summary, otherSummary, UIView(), copyButton, removeButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        row.setCustomSpacing(0, after: copyButton)
        row.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(row)
        headerRow = row
        // Taps outside the buttons fall through to the header control.
        for view in [icon, titleLabel, otherSummary] { view.isUserInteractionEnabled = false }

        header.addAction(UIAction { [weak self] _ in self?.headerTapped() }, for: .touchUpInside)
        header.addAction(UIAction { [weak self] _ in self?.press(true) }, for: [.touchDown, .touchDragEnter])
        header.addAction(UIAction { [weak self] _ in self?.press(false) }, for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
        header.isAccessibilityElement = true
        header.accessibilityTraits = .button
        header.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Copy set") { [weak self] _ in
                self?.flushBeforeDuplicate()
                self?.onDuplicate?()
                return true
            },
            UIAccessibilityCustomAction(name: "Add note") { [weak self] _ in
                guard let self, !self.isSuggested, let onEditNote = self.onEditNote else { return false }
                onEditNote()
                return true
            },
            UIAccessibilityCustomAction(name: "Remove set") { [weak self] _ in
                self?.pendingSave?.cancel()
                self?.pendingSave = nil
                self?.onRemove?()
                return true
            },
        ]

        if isStrength {
            header.accessibilityCustomActions?.insert(contentsOf: [
                UIAccessibilityCustomAction(name: "Type reps") { [weak self] _ in
                    self?.beginTyping(.reps)
                    return true
                },
                UIAccessibilityCustomAction(name: "Type weight") { [weak self] _ in
                    self?.beginTyping(.weight)
                    return true
                },
            ], at: 2)
        }

        rulers.alpha = 0
        rulers.isHidden = true
        rulers.onChange = { [weak self] in self?.rulersChanged() }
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

        collapsedConstraint = rulersClip.heightAnchor.constraint(equalToConstant: 0)
        expandedConstraint = rulersClip.bottomAnchor.constraint(equalTo: rulers.bottomAnchor)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 64),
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
            row.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 40),
            icon.heightAnchor.constraint(equalToConstant: 40),
            copyButton.widthAnchor.constraint(equalToConstant: 44),
            copyButton.heightAnchor.constraint(equalToConstant: 44),
            removeButton.widthAnchor.constraint(equalToConstant: 44),
            removeButton.heightAnchor.constraint(equalToConstant: 44),
        ])
        applyRole()
        refreshSummary()
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Fresh values from the store. Ignored while an edit is waiting to save.
    func update(set: FWHistorySet, number: Int) {
        self.number = number
        guard pendingSave == nil, set != self.set else {
            refreshSummary()
            return
        }
        self.set = set
        if isExpanded {
            rulers.set(weight: set.weight, reps: Int(set.reps.rounded()), notify: false)
        }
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
        if let actions = header.accessibilityCustomActions, actions.count >= 3 {
            actions[1].name = noteView.note == nil ? "Add note" : "Edit note"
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

    func setHistory(_ history: [FWHistorySession]) {
        rulers.setHistory(history)
    }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        guard isStrength, expanded != isExpanded else { return }
        isExpanded = expanded
        if expanded {
            rulers.set(weight: set.weight, reps: max(1, Int(set.reps.rounded())), notify: false)
        } else {
            rulers.endEditing()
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
            ? [(repsPill, cards.reps), (weightPill, cards.weight), (unitLabel, rulers.weightUnitView)]
            : [(cards.reps, repsPill), (cards.weight, weightPill), (rulers.weightUnitView, unitLabel)]
        let sources = motion ? pairs.compactMap { pair -> (copy: UIView, frame: CGRect, target: UIView)? in
            guard !pair.from.isHidden, pair.from.window != nil,
                  let copy = pair.from.snapshotView(afterScreenUpdates: false) else { return nil }
            return (copy, pair.from.convert(pair.from.bounds, to: self), pair.to)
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
                    source.target.alpha = 0
                    travelers.append(source.copy)
                    travelHidden.append(source.target)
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
                    let frame = self.travelFrame(of: source.target, size: source.frame.size)
                    source.copy.center = CGPoint(x: frame.midX, y: frame.midY)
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
        if animated || UIView.inheritedAnimationDuration > 0 {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = motion ? 0.18 : Self.reducedMotionFade
            headerRow.layer.add(fade, forKey: "swap")
        }
        // Collapsing fades the rulers out early, before the clip closes over
        // them, so no ruler content is left behind the shrinking edge.
        if motion, !expanded {
            UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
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
            pill.backgroundColor = color.withAlphaComponent(0.1)
        }
    }

    private func press(_ pressed: Bool) {
        let reduce = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: pressed ? 0.08 : 0.24, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.header.transform = pressed && !reduce ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
            self.header.alpha = pressed ? 0.85 : 1
        }
    }

    private func beginTyping(_ value: FWRulerSetComposer.Value) {
        guard isStrength else { return }
        if !isExpanded {
            if let onExpansionRequested { onExpansionRequested(true) }
            else { setExpanded(true, animated: false) }
        }
        // Focus during the tap so typing needs no second tap after expansion.
        rulers.beginTyping(value)
    }

    private func headerTapped() {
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
        // Wait for the ruler to settle so a scrub saves once.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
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

    /// A suggested set's numbers roll to their new value: up when it rises,
    /// down when it falls. Logged sets and hidden pills just update.
    private func setValue(_ text: String, number: Double, on pill: UILabel) {
        let id = ObjectIdentifier(pill)
        let previous = shownValues[id]
        shownValues[id] = number
        guard pill.text != text else { return }
        defer { pill.text = text }
        guard isSuggested, let previous, previous != number, pill.window != nil,
              !pill.isHidden, !summary.isHidden else { return }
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

    private func refreshSummary() {
        titleLabel.text = "Set \(number)"
        titleLabel.isHidden = !isExpanded
        summary.isHidden = isExpanded || !isStrength
        otherSummary.isHidden = isExpanded || isStrength
        if isStrength {
            setValue("\(Int(set.reps.rounded()))", number: set.reps, on: repsPill)
            setValue(FWFormat.load(set.weight), number: set.weight, on: weightPill)
        } else {
            let text = NSMutableAttributedString()
            for (part, primary) in FWHistoryChartView.parts(set, kind: set.kind) {
                text.append(NSAttributedString(string: part, attributes: [
                    .font: primary ? Self.valueFont : Self.textFont,
                    .foregroundColor: primary ? valueColor : UIColor.secondaryLabel,
                ]))
            }
            otherSummary.attributedText = text
        }
        let values = FWHistoryChartView.parts(set, kind: set.kind).map(\.0).joined()
        header.accessibilityLabel = isSuggested ? "Suggested set, \(values)" : "Set \(number), \(values)"
        header.accessibilityValue = isStrength ? (isExpanded ? "Expanded" : "Collapsed") : nil
        repsInput.accessibilityValue = "\(Int(set.reps.rounded()))"
        weightInput.accessibilityValue = "\(FWFormat.load(set.weight)) lb"
        header.accessibilityHint = isStrength ? (isExpanded ? "Collapse the set editor" : "Edit with the rulers") : "Edit this set"
        copyButton.accessibilityLabel = isSuggested ? "Accept suggested set" : "Copy set \(number)"
        removeButton.accessibilityLabel = isSuggested ? "Dismiss suggested set" : "Remove set \(number)"
        header.accessibilityCustomActions?.first?.name = isSuggested ? "Accept suggested set" : "Copy set"
        header.accessibilityCustomActions?.last?.name = isSuggested ? "Dismiss suggested set" : "Remove set"
    }
}

/// A filled shape with one corner radius on top and another on the bottom,
/// like SwiftUI's `UnevenRoundedRectangle`. Size and radius changes made
/// inside a UIView animation morph the shape with that animation's timing.
final class FWUnevenRoundedView: UIView {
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
private final class FWPassthroughStackView: UIStackView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit is UIControl ? hit : nil
    }
}

// MARK: - Long-press menu

extension FWSetRowView: UIContextMenuInteractionDelegate {
    /// SGym's per-set comment button lives here: Add Note, Copy and Remove.
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isSuggested else { return nil }
        let hasNote = noteView.note != nil
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            let note = UIAction(
                title: hasNote ? "Edit Note" : "Add Note",
                image: UIImage(systemName: hasNote ? "square.and.pencil" : "text.bubble")
            ) { _ in self?.onEditNote?() }
            let copy = UIAction(title: "Copy Set", image: UIImage(systemName: "square.fill.on.square")) { _ in
                self?.flushBeforeDuplicate()
                self?.onDuplicate?()
            }
            let remove = UIAction(title: "Remove Set", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                self?.pendingSave?.cancel()
                self?.pendingSave = nil
                self?.onRemove?()
            }
            return UIMenu(children: [note, copy, remove])
        }
    }
}
