import SwiftUI
import UIKit

/// Native row/card reuse from FastGym; SGym still owns drafts, suggestions and saves.
struct NativeSetRulerPicker: UIViewRepresentable {
    @Binding var weight: Double
    @Binding var reps: Int
    @Binding var isExpanded: Bool
    var setNumber: Int
    var isSuggested: Bool
    var repHistory: [(weight: Double, reps: Int)]
    var recentWeights: [Int]
    var bestEverWeights: [Int]
    var onCopy: () -> Void
    var onRemove: () -> Void
    var onInteractionChanged: (Bool) -> Void
    var onReplayPersonalRecord: (FitnessRulerUnit) -> Void
    var backgroundColor: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeUIView(context: Context) -> NativeWorkoutSetRow { NativeWorkoutSetRow() }

    func updateUIView(_ row: NativeWorkoutSetRow, context: Context) {
        row.onChange = { weight = $0; reps = $1 }
        row.onExpansion = { isExpanded = $0 }
        row.onCopy = onCopy
        row.onRemove = onRemove
        row.onInteractionChanged = onInteractionChanged
        row.onReplayRecord = onReplayPersonalRecord
        // Expanding or collapsing inside a SwiftUI animation moves the values
        // with that same animation, so they land as the frame settles.
        let transaction = context.transaction
        let animates = transaction.animation != nil && !transaction.disablesAnimations
            && !context.environment.accessibilityReduceMotion
        row.configure(weight: weight, reps: reps, expanded: isExpanded, number: setNumber,
                      suggested: isSuggested, history: repHistory, recent: recentWeights, best: bestEverWeights,
                      background: UIColor(cgColor: backgroundColor.resolve(in: context.environment).cgColor), enabled: isEnabled,
                      animator: animates ? { changes, completion in context.animate(changes: changes, completion: completion) } : nil)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NativeWorkoutSetRow, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 320, height: isExpanded ? NativeWorkoutSetRow.expandedHeight : 64)
    }

    static func dismantleUIView(_ row: NativeWorkoutSetRow, coordinator: ()) { row.finishEditing() }
}

final class NativeWorkoutSetRow: UIView {
    static let expandedHeight: CGFloat = 320
    /// Between tertiaryLabel and secondaryLabel, so "@" and "lb" recede
    /// without washing out (FastGym's set summaries).
    static let unitColor = UIColor { UIColor.label.resolvedColor(with: $0).withAlphaComponent(0.45) }
    /// Half the width of a space in the 20 pt summary font.
    static let halfSpace: CGFloat = ((" " as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 20, weight: .semibold)]).width / 2).rounded(.up)
    var onChange: ((Double, Int) -> Void)?
    var onExpansion: ((Bool) -> Void)?
    var onCopy: (() -> Void)?
    var onRemove: (() -> Void)?
    var onInteractionChanged: ((Bool) -> Void)?
    var onReplayRecord: ((FitnessRulerUnit) -> Void)?
    lazy var repsCard = NativeWorkoutRulerCard(unit: .reps, topRadius: 12, bottomRadius: 12)
    lazy var weightCard = NativeWorkoutRulerCard(unit: .pounds, topRadius: 12, bottomRadius: 38)
    private let header = UIButton(type: .custom)
    private let icon = UIImageView()
    private let title = UILabel()
    private let repsButton = UIButton(type: .system)
    private let weightButton = UIButton(type: .system)
    private let separator = UILabel()
    private let unit = UILabel()
    private let copy = UIButton(type: .system)
    private let remove = UIButton(type: .system)
    private let record = UIButton(type: .system)
    private var weight: Double = 0
    private var reps = 1
    private var expanded = false
    private var suggested = false
    private var number = 1
    private var history: [(weight: Double, reps: Int)] = []
    private var bestWeights: [Int] = []
    private var pending: DispatchWorkItem?
    private var dirty = false
    private var reportedInteraction = false
    private var enabled = true
    private var recent: [Int] = []
    private var preparedRulers = false
    private var requestedInput: FitnessRulerUnit?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        header.addAction(UIAction { [weak self] _ in
            guard let self, self.enabled else { return }
            self.finishEditing()
            self.onExpansion?(!self.expanded)
        }, for: .touchUpInside)
        icon.contentMode = .center
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        title.isUserInteractionEnabled = false
        icon.isUserInteractionEnabled = false
        separator.text = "@"; unit.text = "lb"
        for label in [separator, unit] { label.font = .systemFont(ofSize: 20, weight: .semibold); label.textColor = Self.unitColor }
        for (button, input) in [(repsButton, FitnessRulerUnit.reps), (weightButton, .pounds)] {
            button.layer.cornerRadius = 12
            button.layer.cornerCurve = .continuous
            // Rolling digits stay inside the pill.
            button.clipsToBounds = true
            button.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
            var config = UIButton.Configuration.plain()
            config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
                return attributes
            }
            button.configuration = config
            button.addAction(UIAction { [weak self] _ in self?.openInput(input) }, for: .touchUpInside)
        }
        copy.addAction(UIAction { [weak self] _ in _ = self?.performCopy() }, for: .touchUpInside)
        remove.addAction(UIAction { [weak self] _ in _ = self?.performRemoval() }, for: .touchUpInside)
        record.setImage(UIImage(systemName: "trophy.fill"), for: .normal)
        record.tintColor = .systemIndigo
        record.accessibilityLabel = "Replay personal record"
        record.addAction(UIAction { [weak self] _ in _ = self?.replayRecord() }, for: .touchUpInside)
        for control in [icon, title, repsButton, separator, weightButton, unit, record, copy, remove] { header.addSubview(control) }
        addSubview(header)
        NotificationCenter.default.addObserver(self, selector: #selector(backgrounding), name: UIApplication.willResignActiveNotification, object: nil)
    }

    private func prepareRulers() {
        guard !preparedRulers else { return }
        preparedRulers = true
        addSubview(repsCard); addSubview(weightCard)
        repsCard.onValueChanged = { [weak self] value in self?.edit(reps: Int(value.rounded())) }
        weightCard.onValueChanged = { [weak self] value in self?.edit(weight: value) }
        for card in [repsCard, weightCard] { card.onInteractionChanged = { [weak self] _ in self?.interactionChanged() } }
        repsCard.onReplayRecord = { [weak self] in self?.finishEditing(); self?.onReplayRecord?(.reps) }
        weightCard.onReplayRecord = { [weak self] in self?.finishEditing(); self?.onReplayRecord?(.pounds) }
    }

    required init?(coder: NSCoder) { nil }
    deinit { NotificationCenter.default.removeObserver(self) }

    typealias Animator = (_ changes: @escaping () -> Void, _ completion: (() -> Void)?) -> Void

    func configure(weight: Double, reps: Int, expanded: Bool, number: Int, suggested: Bool,
                   history: [(weight: Double, reps: Int)], recent: [Int], best: [Int], background: UIColor, enabled: Bool,
                   animator: Animator? = nil) {
        if !dirty && (!preparedRulers || (!repsCard.isInteracting && !weightCard.isInteracting)) {
            self.weight = weight; self.reps = reps
        }
        self.number = number; self.suggested = suggested; self.history = history; self.bestWeights = best
        self.enabled = enabled
        isUserInteractionEnabled = enabled
        accessibilityElementsHidden = !enabled
        let travel = expanded != self.expanded && window != nil && bounds.width > 0 ? animator : nil
        if expanded { prepareRulers() }
        let sources = travel != nil ? captureTravelSources(expanding: expanded) : []
        self.expanded = expanded
        header.backgroundColor = background
        if preparedRulers {
            repsCard.backgroundColor = background; weightCard.backgroundColor = background
            if expanded || travel == nil {
                cardFade += 1
                for card in [repsCard, weightCard] { card.isHidden = !expanded; card.alpha = 1 }
            }
            let accent: UIColor? = suggested ? .systemBlue : nil
            repsCard.setAccent(accent); weightCard.setAccent(accent)
            if self.recent != recent { weightCard.ruler.recentValues = recent; self.recent = recent }
            if weightCard.ruler.bestEverValues != best { weightCard.ruler.bestEverValues = best }
            weightCard.setValue(self.weight, animated: false)
            repsCard.setValue(Double(self.reps), animated: false)
        }
        if expanded, let input = requestedInput {
            requestedInput = nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.expanded else { return }
                (input == .reps ? self.repsCard : self.weightCard).startTyping()
            }
        }
        refresh()
        setNeedsLayout()
        if let travel { startTravel(sources, expanding: expanded, animator: travel) }
    }

    // MARK: - Values travelling between the header and the ruler cards

    /// Copies of "6 @" and "75 lb" while they travel, and the real views they
    /// stand in for, hidden until the copies land.
    private var travelers: [UIView] = []
    private var travelHidden: [UIView] = []
    private var travelGeneration = 0
    private var cardFade = 0

    private struct TravelSource { var copy: UIView; var frame: CGRect; var target: UIView }

    /// Snapshot the visible values before the state flips. The header pills
    /// travel down into their cards on expand, and back up on collapse.
    private func captureTravelSources(expanding: Bool) -> [TravelSource] {
        endTravel()
        guard preparedRulers else { return [] }
        UIView.performWithoutAnimation { layoutIfNeeded(); repsCard.layoutIfNeeded(); weightCard.layoutIfNeeded() }
        let pairs: [(from: UIView, to: UIView)] = expanding
            ? [(repsButton, repsCard.valueButton), (weightButton, weightCard.valueButton), (unit, weightCard.unitLabel)]
            : [(repsCard.valueButton, repsButton), (weightCard.valueButton, weightButton), (weightCard.unitLabel, unit)]
        return pairs.compactMap { pair in
            guard !pair.from.isHidden, !pair.to.isHidden || pair.to.isDescendant(of: header),
                  pair.from.window != nil, let copy = pair.from.snapshotView(afterScreenUpdates: false) else { return nil }
            return TravelSource(copy: copy, frame: pair.from.convert(pair.from.bounds, to: self), target: pair.to)
        }
    }

    private func startTravel(_ sources: [TravelSource], expanding: Bool, animator: Animator) {
        travelGeneration += 1
        let generation = travelGeneration
        UIView.performWithoutAnimation {
            layoutIfNeeded()
            if preparedRulers { repsCard.layoutIfNeeded(); weightCard.layoutIfNeeded() }
        }
        if !expanding, preparedRulers {
            // The rulers fade out early while the frame closes over them.
            cardFade += 1
            let fade = cardFade
            UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
                self.repsCard.alpha = 0; self.weightCard.alpha = 0
            } completion: { _ in
                guard self.cardFade == fade, !self.expanded else { return }
                for card in [self.repsCard, self.weightCard] { card.isHidden = true; card.alpha = 1 }
            }
        }
        // The reps value leads; "@" rides beside it and fades, since the
        // cards have none. "lb" may sit out while the increments show.
        guard sources.count >= 2, sources[0].target === (expanding ? repsCard.valueButton : repsButton) else { return }
        let reps = sources[0]
        let headerReps = repsButton.convert(repsButton.bounds, to: self)
        let headerAt = separator.convert(separator.bounds, to: self)
        let atOffset = CGPoint(x: headerAt.minX - headerReps.minX, y: headerAt.midY - headerReps.midY)
        let at = UILabel()
        at.text = separator.text
        at.font = separator.font
        at.textColor = separator.textColor
        at.sizeToFit()
        func atCenter(followingRepsAt frame: CGRect) -> CGPoint {
            CGPoint(x: frame.minX + atOffset.x + at.bounds.width / 2, y: frame.midY + atOffset.y)
        }
        UIView.performWithoutAnimation {
            for source in sources {
                source.copy.frame = source.frame
                addSubview(source.copy)
                travelers.append(source.copy)
                source.target.alpha = 0
                travelHidden.append(source.target)
            }
            if !expanding {
                for view in [repsCard.valueButton, weightCard.valueButton, weightCard.unitLabel, separator] {
                    view.alpha = 0
                    travelHidden.append(view)
                }
            }
            at.center = atCenter(followingRepsAt: reps.frame)
            at.alpha = expanding ? 1 : 0
            addSubview(at)
            travelers.append(at)
        }
        let repsLanding = travelFrame(of: reps.target, size: reps.frame.size)
        animator({
            for source in sources {
                let frame = self.travelFrame(of: source.target, size: source.frame.size)
                source.copy.center = CGPoint(x: frame.midX, y: frame.midY)
            }
            at.center = atCenter(followingRepsAt: repsLanding)
            at.alpha = expanding ? 0 : 1
        }, { [weak self] in
            guard let self, self.travelGeneration == generation else { return }
            self.endTravel()
        })
    }

    /// Where a travelling value lands, in this view. The cards never move
    /// inside the row (only the row's clip grows), so their final spot is
    /// known now. Leading edges align, so a wider pill does not shift the number.
    private func travelFrame(of target: UIView, size: CGSize) -> CGRect {
        let frame = target.convert(target.bounds, to: self)
        return CGRect(x: frame.minX, y: frame.midY - size.height / 2, width: size.width, height: size.height)
    }

    private func endTravel() {
        travelers.forEach { $0.removeFromSuperview() }
        travelHidden.forEach { $0.alpha = 1 }
        travelers = []
        travelHidden = []
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 64)
        let mask = (header.layer.mask as? CAShapeLayer) ?? CAShapeLayer()
        mask.path = Self.roundedPath(in: header.bounds, top: 24, bottom: expanded ? 12 : 24)
        header.layer.mask = mask
        icon.frame = CGRect(x: 10, y: 12, width: 40, height: 40)
        copy.frame = CGRect(x: bounds.width - 96, y: 10, width: 44, height: 44)
        remove.frame = CGRect(x: bounds.width - 52, y: 10, width: 44, height: 44)
        title.frame = CGRect(x: 58, y: 0, width: max(0, bounds.width - 158), height: 64)
        // "25 @ 120 lb": half-width spaces around the faint "@" and before "lb".
        var x: CGFloat = 58
        for view in [repsButton, separator, weightButton, unit] {
            let width = view.sizeThatFits(CGSize(width: 160, height: 34)).width
            view.frame = CGRect(x: x, y: 15, width: width, height: 34)
            x += width + Self.halfSpace
        }
        record.frame = CGRect(x: min(x + 4, copy.frame.minX - 32), y: 10, width: 30, height: 44)
        if preparedRulers {
            // The cards keep a fixed place in the row; only the row's clip
            // animates, so they never grow out of a zero frame.
            UIView.performWithoutAnimation {
                repsCard.frame = CGRect(x: 0, y: 68, width: bounds.width, height: 124)
                weightCard.frame = CGRect(x: 0, y: 196, width: bounds.width, height: 124)
            }
        }
    }

    private func refresh() {
        let accent: UIColor = suggested ? .systemBlue : .fitnessRulerAccent
        icon.image = UIImage(systemName: suggested ? "sparkle" : "chevron.down")
        icon.tintColor = suggested ? accent : .label
        icon.transform = !suggested && expanded ? CGAffineTransform(rotationAngle: .pi) : .identity
        title.text = "Set \(number)"; title.isHidden = !expanded
        for view in [repsButton, separator, weightButton, unit] { view.isHidden = expanded }
        roll(repsButton, to: String(reps), number: Double(reps))
        roll(weightButton, to: FitnessRulerUnit.numberString(weight), number: weight)
        for button in [repsButton, weightButton] { button.tintColor = accent; button.backgroundColor = accent.withAlphaComponent(0.1) }
        copy.setImage(UIImage(systemName: suggested ? "checkmark" : "square.fill.on.square"), for: .normal)
        remove.setImage(UIImage(systemName: suggested ? "xmark" : "delete.left.fill"), for: .normal)
        copy.tintColor = .label; remove.tintColor = .label
        copy.accessibilityLabel = suggested ? "Accept suggested set" : "Copy set"
        remove.accessibilityLabel = suggested ? "Dismiss suggested set" : "Remove set"
        repsButton.accessibilityLabel = "Edit reps, \(reps)"
        weightButton.accessibilityLabel = "Edit weight, \(FitnessRulerUnit.numberString(weight)) pounds"
        header.accessibilityLabel = "\(suggested ? "Suggested set" : "Set \(number)"), \(reps) reps at \(weight) pounds"
        header.accessibilityValue = expanded ? "Expanded" : "Collapsed"
        header.isAccessibilityElement = true
        header.accessibilityTraits = .button
        header.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: suggested ? "Accept suggested set" : "Copy set") { [weak self] _ in
                self?.performCopy() ?? false
            },
            UIAccessibilityCustomAction(name: suggested ? "Dismiss suggested set" : "Remove set") { [weak self] _ in
                self?.performRemoval() ?? false
            },
            UIAccessibilityCustomAction(name: "Edit weight") { [weak self] _ in self?.openInput(.pounds); return true },
            UIAccessibilityCustomAction(name: "Edit reps") { [weak self] _ in self?.openInput(.reps); return true }
        ]
        let atWeight = history.filter { abs($0.weight - weight) < 0.001 && $0.reps > 0 }
        let bestReps = HistoricalSet.bestReps(at: weight, performances: history)
        let markers = bestReps.map { [$0] } ?? []
        if preparedRulers {
            repsCard.ruler.previousValue = atWeight.first?.reps
            if repsCard.ruler.bestEverValues != markers { repsCard.ruler.bestEverValues = markers }
        }
        let newWeight = bestWeights.max().map { weight > Double($0) } ?? false
        let newReps = bestReps.map { reps > $0 } ?? false
        record.isHidden = expanded || !(newWeight || newReps)
        if preparedRulers { weightCard.setRecordVisible(newWeight); repsCard.setRecordVisible(newReps) }
    }

    /// The number each pill shows, to tell which way it changed.
    private var shownValues: [ObjectIdentifier: Double] = [:]

    /// A suggested set's numbers roll to their new value: up when it rises,
    /// down when it falls. Logged sets and hidden pills just update.
    private func roll(_ pill: UIButton, to text: String, number: Double) {
        let id = ObjectIdentifier(pill)
        let previous = shownValues[id]
        shownValues[id] = number
        guard pill.title(for: .normal) != text else { return }
        defer { pill.setTitle(text, for: .normal) }
        guard suggested, let previous, previous != number, pill.window != nil, !pill.isHidden else { return }
        let roll = CATransition()
        if UIAccessibility.isReduceMotionEnabled {
            roll.type = .fade
            roll.duration = 0.15
        } else {
            roll.type = .push
            roll.subtype = number > previous ? .fromTop : .fromBottom
            roll.duration = 0.28
            roll.timingFunction = CAMediaTimingFunction(name: .easeOut)
        }
        pill.layer.add(roll, forKey: "roll")
    }

    private func replayRecord() -> Bool {
        guard enabled, !record.isHidden else { return false }
        let unit: FitnessRulerUnit = bestWeights.max().map { weight > Double($0) } == true ? .pounds : .reps
        finishEditing()
        onReplayRecord?(unit)
        return true
    }

    private func performCopy() -> Bool {
        guard enabled else { return false }
        finishEditing(); onCopy?(); return true
    }

    private func performRemoval() -> Bool {
        guard enabled else { return false }
        finishEditing(); onRemove?(); return true
    }

    private func openInput(_ unit: FitnessRulerUnit) {
        guard enabled else { return }
        finishEditing()
        if expanded {
            (unit == .reps ? repsCard : weightCard).startTyping()
        } else {
            requestedInput = unit
            onExpansion?(true)
        }
    }

    func edit(weight: Double? = nil, reps: Int? = nil) {
        guard enabled else { return }
        if let weight { self.weight = weight }
        if let reps { self.reps = reps }
        dirty = true
        refresh()
        reportInteraction(true)
        pending?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self, !self.repsCard.isInteracting, !self.weightCard.isInteracting else { return }
            self.publish()
        }
        pending = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: task)
    }

    private func interactionChanged() {
        if repsCard.isInteracting || weightCard.isInteracting { reportInteraction(true) }
        else { publish() }
    }

    private func reportInteraction(_ active: Bool) {
        guard active != reportedInteraction else { return }
        reportedInteraction = active
        onInteractionChanged?(active)
    }

    private func publish() {
        pending?.cancel(); pending = nil
        if dirty { dirty = false; if enabled { onChange?(weight, reps) } }
        reportInteraction(false)
    }

    func finishEditing() {
        if preparedRulers { repsCard.finishTyping(); weightCard.finishTyping() }
        publish()
    }
    @objc private func backgrounding() { finishEditing() }

    static func roundedPath(in rect: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
        // SwiftUI provides the animated outer clip; native cards retain their geometry.
        let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                          bottomTrailingRadius: bottom, topTrailingRadius: top)
        return shape.path(in: rect).cgPath
    }
}
