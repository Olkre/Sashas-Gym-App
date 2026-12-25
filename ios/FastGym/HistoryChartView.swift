import UIKit

/// Exercise history chart, ported from SGym's `ProgressChartView`: one stacked
/// bar per session that scrolls sideways, a Reps/Weight/1RM switch, a live
/// "Current" bar for this session, and a tap-to-inspect caption.
final class HistoryChartView: UIView {
    enum Axis {
        /// Reps, or time for timed exercises. Bars stack every set.
        case reps
        /// Weight, or intensity for timed exercises. Bars climb to the heaviest set.
        case weight
        /// Estimated one-rep max: one bar per session for its best set (strength only).
        case oneRepMax
    }

    struct Session: Equatable {
        var id: String
        var date: Date?
        var sets: [HistorySet]
        var isCurrent: Bool
    }

    /// Sessions oldest first; the current session (if any) comes last.
    private var sessions: [Session] = []
    private var history: [HistorySession] = []
    private var currentSets: [HistorySet] = []
    private var kind = "strength"
    private var axis: Axis = .weight
    private var userPickedAxis = false
    private var selectedID: String?
    private var oneRepMaxRecordID: String?

    /// Holding a set in a past session's bar copies it into the live
    /// workout; same contract as `PreviousEntriesListView.onCopySet`.
    var onCopySet: ((HistorySet, UIView?, @escaping () -> Void) -> Void)? {
        didSet { if !sessions.isEmpty { rebuild(scrollToEnd: false) } }
    }
    var canCopySet: () -> Bool = { true }
    /// Same contract as `PreviousEntriesListView.onPickSet`.
    var onPickSet: PickSetHandler?

    /// Reps/Weight/1RM switch. The page shows it beside its "Previously" title.
    let axisControl = UISegmentedControl()
    private let scroll = UIScrollView()
    private let barsStack = UIStackView()
    /// The 1RM axis's line through the session dots, under the bars.
    private let trend = TrendView()
    /// Faint dotted guides behind the bars.
    private let grid = DottedGridView()
    private let captionTitle = UILabel()
    private let captionDetail = UILabel()
    private let captionBody = UILabel()
    /// The sets shown in the caption, with where each sits in its text, so
    /// a hold there can lift one into the workout like a bar's set.
    private var captionSets: [(set: HistorySet, range: NSRange)] = []
    private let emptyLabel = UILabel()
    /// The "No earlier sessions" message: an icon above the label, centered in the chart.
    private let emptyState = UIStackView()
    private let emptyIcon = UIImageView()

    static let barWidth: CGFloat = 58
    static let barSpacing: CGFloat = 6
    static let chartHeight: CGFloat = 200
    fileprivate static let dateLabelGap: CGFloat = 8
    /// The chart spans the page; bars and caption keep SGym's 30 pt inset.
    static let sideInset: CGFloat = 30
    static let stackColors: [UIColor] = [
        UIColor(red: 0.14, green: 0.39, blue: 0.94, alpha: 1),
        UIColor(red: 0.21, green: 0.52, blue: 0.98, alpha: 1),
        UIColor(red: 0.34, green: 0.65, blue: 1, alpha: 1),
        UIColor(red: 0.52, green: 0.76, blue: 1, alpha: 1),
    ]
    /// Experiment: every bar on Liquid Glass with translucent set colors.
    static let glassBars = true
    static let recordColor = UIColor(red: 1, green: 0.68, blue: 0.18, alpha: 1)
    /// Trophy icons: the record amber on dark backgrounds, a deeper amber
    /// that stays visible on light ones.
    static let recordTint = UIColor { traits in
        traits.userInterfaceStyle == .dark ? recordColor : UIColor(red: 0.89, green: 0.53, blue: 0, alpha: 1)
    }
    /// Glass fill for the live "Current" column. Stronger in dark mode so the
    /// outlined bar does not disappear into the page.
    static let currentBarGlassTint = UIColor { traits in
        stackColors[0].withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.34 : 0.08)
    }
    /// In-bar set labels on the Current column: blue on light glass, white on
    /// the darker dark-mode fill.
    static let currentBarLabelColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.95)
            : stackColors[0]
    }
    /// Segment fill under the Current glass. Clear in light mode (outline only);
    /// a translucent blue in dark mode so the column still reads as a bar.
    static let currentBarFill = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? stackColors[0].withAlphaComponent(0.42)
            : .clear
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        axisControl.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            self.userPickedAxis = true
            self.axis = self.axisForSelectedSegment()
            self.rebuild(scrollToEnd: false, morph: true)
        }, for: .valueChanged)
        axisControl.setContentHuggingPriority(.required, for: .horizontal)

        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.clipsToBounds = true
        scroll.contentInset = UIEdgeInsets(top: 0, left: Self.sideInset, bottom: 0, right: Self.sideInset)
        barsStack.axis = .horizontal
        barsStack.alignment = .bottom
        barsStack.spacing = Self.barSpacing
        barsStack.translatesAutoresizingMaskIntoConstraints = false
        grid.translatesAutoresizingMaskIntoConstraints = false
        // The bars' tracks already give the scale; the guides stay off.
        grid.isHidden = true
        addSubview(grid)
        scroll.addSubview(trend)
        scroll.addSubview(barsStack)
        let deselect = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped))
        deselect.cancelsTouchesInView = false
        scroll.addGestureRecognizer(deselect)

        emptyLabel.text = "No earlier sessions"
        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        emptyIcon.image = UIImage(systemName: "chart.bar.xaxis")?.withConfiguration(
            UIImage.SymbolConfiguration(pointSize: 30, weight: .regular)
        )
        emptyIcon.tintColor = .tertiaryLabel
        emptyIcon.contentMode = .scaleAspectFit
        emptyState.axis = .vertical
        emptyState.alignment = .center
        emptyState.spacing = 8
        emptyState.addArrangedSubview(emptyIcon)
        emptyState.addArrangedSubview(emptyLabel)
        emptyState.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(emptyState)

        captionTitle.font = .systemFont(ofSize: 14, weight: .semibold)
        captionDetail.font = .systemFont(ofSize: 12, weight: .medium)
        captionDetail.textColor = .secondaryLabel
        captionBody.font = .systemFont(ofSize: 13.5, weight: .semibold)
        captionBody.numberOfLines = 0
        captionBody.lineBreakMode = .byWordWrapping
        captionBody.isUserInteractionEnabled = true
        let captionPress = UILongPressGestureRecognizer(target: self, action: #selector(captionPressed(_:)))
        captionPress.minimumPressDuration = 0.35
        captionBody.addGestureRecognizer(captionPress)
        let captionHeader = UIStackView(arrangedSubviews: [captionTitle, captionDetail, UIView()])
        captionHeader.axis = .horizontal
        captionHeader.spacing = 7
        captionHeader.alignment = .firstBaseline
        let caption = UIStackView(arrangedSubviews: [captionHeader, captionBody])
        caption.axis = .vertical
        caption.spacing = 5

        caption.isLayoutMarginsRelativeArrangement = true
        caption.layoutMargins = UIEdgeInsets(top: 0, left: Self.sideInset, bottom: 0, right: Self.sideInset)
        let stack = UIStackView(arrangedSubviews: [scroll, caption])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.heightAnchor.constraint(equalToConstant: Self.chartHeight + 42 + Self.dateLabelGap),
            caption.heightAnchor.constraint(greaterThanOrEqualToConstant: 42),
            barsStack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
            barsStack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            barsStack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            barsStack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            barsStack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor, constant: -24),
            barsStack.widthAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * Self.sideInset),
            grid.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            grid.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            grid.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            grid.heightAnchor.constraint(equalToConstant: Self.chartHeight),
            emptyState.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor),
        ])
        configureAxisControl()
        rebuild(scrollToEnd: true)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (chart: HistoryChartView, _) in
            chart.updateCaption()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(weightUnitChanged), name: WeightUnit.didChange, object: nil)
    }

    @objc private func weightUnitChanged() { rebuild(scrollToEnd: false) }

    required init?(coder: NSCoder) {
        nil
    }

    // MARK: - Data

    /// Earlier sessions, newest first, as `GymStore.loadHistory` returns them.
    func setHistory(_ newestFirst: [HistorySession], kind: String) {
        let kindChanged = kind != self.kind
        self.kind = kind
        history = newestFirst
        if kindChanged { configureAxisControl() }
        if !userPickedAxis { axis = preferredAxis() }
        axisControl.selectedSegmentIndex = segmentIndex(for: axis)
        rebuild(scrollToEnd: true)
    }

    /// This session's logged sets; they show as the outlined "Current" bar.
    ///
    /// Bars are rebuilt and laid out at once, outside any page animation, so
    /// existing bars keep their places instead of flying in from zero. The
    /// Current column slides in the first time; later sets update it in place.
    func setCurrent(_ sets: [HistorySet]) {
        guard sets != currentSets else { return }
        let wasEmpty = currentSets.isEmpty
        currentSets = sets
        if wasEmpty, !sets.isEmpty { selectedID = Self.currentID }
        UIView.performWithoutAnimation {
            rebuild(scrollToEnd: wasEmpty != sets.isEmpty)
            layoutIfNeeded()
        }
        guard wasEmpty, !sets.isEmpty, window != nil, !UIAccessibility.isReduceMotionEnabled,
              let current = barsStack.arrangedSubviews.last(where: { ($0 as? BarView)?.session.id == Self.currentID }) else { return }
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = 12
        slide.toValue = 0
        slide.duration = 0.24
        slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        current.layer.add(slide, forKey: "currentBarSlide")
    }

    private static let currentID = "current-session"

    /// While the first history load is in flight, don't claim there are no sessions.
    var isLoading = false {
        didSet { emptyState.isHidden = !sessions.isEmpty || isLoading }
    }

    /// No earlier sessions and nothing logged now.
    var isEmpty: Bool { sessions.isEmpty }

    private var isTimed: Bool { kind != "strength" }

    private func configureAxisControl() {
        axisControl.removeAllSegments()
        // SGym's order: the count first, the load second.
        let titles: (String, String)? = switch kind {
        case "holds": ("Time", "Quality")
        case "cardio": ("Time", "Distance")
        case "activity": ("Time", "Effort")
        default: ("Reps", "Weight")
        }
        if let titles {
            axisControl.insertSegment(withTitle: titles.0, at: 0, animated: false)
            axisControl.insertSegment(withTitle: titles.1, at: 1, animated: false)
            if !isTimed {
                axisControl.insertSegment(withTitle: "1RM", at: 2, animated: false)
            }
            axisControl.isHidden = false
        } else {
            axisControl.isHidden = true
            axis = .reps
        }
        if isTimed, axis == .oneRepMax { axis = .weight }
        axisControl.selectedSegmentIndex = segmentIndex(for: axis)
    }

    private func segmentIndex(for axis: Axis) -> Int {
        switch axis {
        case .reps: 0
        case .weight: 1
        case .oneRepMax: 2
        }
    }

    private func axisForSelectedSegment() -> Axis {
        switch axisControl.selectedSegmentIndex {
        case 0: .reps
        case 2: .oneRepMax
        default: .weight
        }
    }

    /// Epley estimate, the formula SGym uses for set suggestions
    /// (`WorkoutRowsModels`). A single rep is its own max.
    static func estimatedOneRepMax(_ set: HistorySet) -> Double {
        guard set.weight > 0, set.reps > 0 else { return 0 }
        if set.reps <= 1 { return set.weight }
        return set.weight * (1 + set.reps / 30)
    }

    /// The session's set with the highest estimated 1RM.
    private func bestOneRepMaxSet(_ sets: [HistorySet]) -> (set: HistorySet, value: Double)? {
        let best = sets.map { (set: $0, value: Self.estimatedOneRepMax($0)) }
            .filter { $0.value > 0 }
            .max { $0.value < $1.value }
        return best
    }

    /// The first (oldest) session that reached the highest estimated 1RM.
    private func oneRepMaxRecord() -> (session: Session, set: HistorySet, value: Double)? {
        var record: (session: Session, set: HistorySet, value: Double)?
        for session in sessions {
            guard let best = bestOneRepMaxSet(session.sets) else { continue }
            if record == nil || best.value > record!.value + 0.001 {
                record = (session, best.set, best.value)
            }
        }
        return record
    }

    /// Weight when sets carry load, otherwise reps (or time for timed work).
    private func preferredAxis() -> Axis {
        if isTimed { return .reps }
        let sets = history.flatMap(\.sets) + currentSets
        return sets.contains { $0.weight > 0 } ? .weight : .reps
    }

    // MARK: - Layout

    /// `morph` keeps the existing bars and animates them to the new axis's
    /// heights when the sessions are unchanged (the Reps/Weight/1RM switch).
    private func rebuild(scrollToEnd: Bool, morph: Bool = false) {
        sessions = history.reversed().enumerated().map { index, session in
            Session(id: "h\(history.count - 1 - index)-\(session.date.timeIntervalSince1970)", date: session.date, sets: session.sets, isCurrent: false)
        }
        if !currentSets.isEmpty {
            sessions.append(Session(id: Self.currentID, date: nil, sets: currentSets, isCurrent: true))
        }
        if let selectedID, !sessions.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
        if selectedID == nil { selectedID = sessions.last?.id }

        let record = personalRecord()
        oneRepMaxRecordID = axis == .oneRepMax ? oneRepMaxRecord()?.session.id : nil
        let maxValue = maximum()
        let usesWeightScale = axis == .weight && !isTimed
        let existing = barsStack.arrangedSubviews.compactMap { $0 as? BarView }
        if morph, existing.map(\.session) == sessions {
            let animated = window != nil
            // Bars on screen spring one after another, left to right.
            let visible = barsStack.convert(scroll.bounds, from: scroll)
            var order = 0
            for bar in existing {
                var delay: TimeInterval = 0
                if bar.frame.intersects(visible) {
                    delay = Double(order) * 0.022
                    order += 1
                }
                bar.update(
                    segments(for: bar.session, record: record, maxValue: maxValue),
                    usesWeightScale: usesWeightScale, animated: animated, delay: delay
                )
            }
            updateCaption()
            updateTrend(animated: animated)
            return
        }

        barsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for session in sessions {
            let bar = BarView(
                session: session,
                segments: segments(for: session, record: record, maxValue: maxValue),
                usesWeightScale: usesWeightScale,
                selected: session.id == selectedID
            )
            bar.addAction(UIAction { [weak self] _ in self?.select(session.id) }, for: .touchUpInside)
            if onCopySet != nil, !session.sets.isEmpty {
                let press = UILongPressGestureRecognizer(target: self, action: #selector(barPressed(_:)))
                press.minimumPressDuration = 0.35
                bar.addGestureRecognizer(press)
                bar.accessibilityCustomActions = session.sets.map { set in
                    let text = SetSummary([set.summarySet]).accessibilityLabel
                    return UIAccessibilityCustomAction(name: String(format: AppLanguage.text("Add %@ to this workout"), text)) { [weak self] _ in
                        guard let self, self.canCopySet() else { return false }
                        self.onCopySet?(set, nil, {})
                        return true
                    }
                }
            }
            barsStack.addArrangedSubview(bar)
        }
        // Trailing filler keeps a short history left-aligned.
        let filler = UIView()
        filler.setContentHuggingPriority(.defaultLow, for: .horizontal)
        barsStack.addArrangedSubview(filler)
        emptyState.isHidden = !sessions.isEmpty || isLoading
        updateCaption()
        if scrollToEnd {
            layoutIfNeeded()
            scrollToNewest()
        }
        updateTrend(animated: false)
    }

    /// Draws (or hides) the 1RM line through the bars' dots, from their
    /// final positions; the line draws itself in after the bars become dots.
    private func updateTrend(animated: Bool) {
        layoutIfNeeded()
        trend.frame = barsStack.frame
        let points = barsStack.arrangedSubviews.compactMap { view -> CGPoint? in
            guard let bar = view as? BarView, let point = bar.markerPoint else { return nil }
            return bar.convert(point, to: barsStack)
        }
        let baseline = barsStack.arrangedSubviews.first { $0 is BarView }
            .map { $0.convert(CGPoint(x: 0, y: Self.chartHeight), to: barsStack).y } ?? barsStack.bounds.height
        trend.setPoints(axis == .oneRepMax ? points : [], baseline: baseline, animated: animated && window != nil)
    }

    override func layoutSubviews() {
        let before = scroll.bounds.width
        super.layoutSubviews()
        if trend.frame != barsStack.frame {
            updateTrend(animated: false)
        }
        // First real layout: start at the newest session.
        if before != scroll.bounds.width, scroll.bounds.width > 0 {
            scrollToNewest()
        }
    }

    private func scrollToNewest() {
        let maxX = max(-scroll.contentInset.left, scroll.contentSize.width - scroll.bounds.width + scroll.contentInset.right)
        scroll.contentOffset = CGPoint(x: maxX, y: 0)
    }

    private func select(_ id: String) {
        UISelectionFeedbackGenerator().selectionChanged()
        selectedID = selectedID == id ? nil : id
        for case let bar as BarView in barsStack.arrangedSubviews {
            bar.setSelected(bar.session.id == selectedID, animated: true)
        }
        updateCaption()
    }

    /// Picks the set under the finger, lifts it above the bar as a chip and
    /// hands it to `onPickSet`.
    @objc private func barPressed(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, let bar = press.view as? BarView, let window, canCopySet(),
              let pick = bar.pick(at: press.location(in: bar)) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let rect = bar.convert(pick.rect, to: window)
        pick.label?.alpha = 0.25
        let restore: () -> Void = { [weak label = pick.label] in
            UIView.animate(withDuration: 0.2) { label?.alpha = 1 }
        }
        let chip = PreviousEntriesListView.liftChip(for: pick.set, kind: kind, over: rect, in: window)
        onPickSet?(pick.set, chip, press, restore)
    }

    /// Same as `barPressed`, for a set in the caption below the chart.
    @objc private func captionPressed(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, onCopySet != nil, let window, canCopySet(),
              let text = captionBody.attributedText,
              let pick = captionSet(at: press.location(in: captionBody)) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let dimmed = NSMutableAttributedString(attributedString: text)
        dimmed.addAttribute(.foregroundColor, value: UIColor.label.withAlphaComponent(0.15), range: pick.range)
        captionBody.attributedText = dimmed
        let restore: () -> Void = { [weak self] in
            guard let self, self.captionBody.attributedText == dimmed else { return }
            UIView.transition(with: self.captionBody, duration: 0.2, options: .transitionCrossDissolve) {
                self.captionBody.attributedText = text
            }
        }
        let rect = captionBody.convert(pick.rect, to: window)
        let chip = PreviousEntriesListView.liftChip(for: pick.set, kind: kind, over: rect, in: window)
        onPickSet?(pick.set, chip, press, restore)
    }

    /// The caption set under `point` (in the caption label), laid out the
    /// way the label draws it: wrapped to its width and centered vertically.
    private func captionSet(at point: CGPoint) -> (set: HistorySet, range: NSRange, rect: CGRect)? {
        guard let text = captionBody.attributedText, !captionSets.isEmpty, captionBody.bounds.width > 0 else { return nil }
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: captionBody.bounds.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.lineBreakMode = captionBody.lineBreakMode
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        let used = layout.usedRect(for: container)
        let top = max(0, (captionBody.bounds.height - used.height) / 2)
        let local = CGPoint(x: point.x, y: point.y - top)
        for entry in captionSets where NSMaxRange(entry.range) <= text.length {
            let glyphs = layout.glyphRange(forCharacterRange: entry.range, actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            if rect.insetBy(dx: -4, dy: -3).contains(local) {
                return (entry.set, entry.range, rect.offsetBy(dx: 0, dy: top))
            }
        }
        return nil
    }

    @objc private func backgroundTapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: barsStack)
        guard selectedID != nil,
              !barsStack.arrangedSubviews.contains(where: { $0 is BarView && $0.frame.contains(point) }) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        selectedID = nil
        for case let bar as BarView in barsStack.arrangedSubviews {
            bar.setSelected(false, animated: true)
        }
        updateCaption()
    }

    private func updateCaption() {
        if let selectedID, let session = sessions.first(where: { $0.id == selectedID }) {
            captionTitle.text = session.isCurrent ? "Now" : session.date.map(Self.longDate.string(from:)) ?? ""
            captionDetail.text = session.isCurrent ? "Current session" : relative(session.date)
            if axis == .oneRepMax {
                updateOneRepMaxCaption(bestOneRepMaxSet(session.sets))
            } else {
                updateSetsCaption(session.sets)
            }
        } else if axis == .oneRepMax, let record = oneRepMaxRecord() {
            captionTitle.text = "Best estimated 1RM"
            captionDetail.text = relative(record.session.date)
            updateOneRepMaxCaption((record.set, record.value))
        } else if let record = personalRecordSet() {
            captionTitle.text = "Personal record"
            captionDetail.text = relative(record.date)
            updateSetsCaption([record.set])
        } else {
            captionTitle.text = nil
            captionDetail.text = nil
            captionBody.attributedText = nil
            captionBody.accessibilityLabel = nil
            captionSets = []
        }
        accessibilityLabel = [captionTitle.text, captionDetail.text, captionBody.accessibilityLabel]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private func relative(_ date: Date?) -> String {
        guard let date else { return "" }
        return Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    /// "≈ 187 lb est. 1RM  •  from 8 @ 150 lb".
    private func updateOneRepMaxCaption(_ best: (set: HistorySet, value: Double)?) {
        let font = SetSummary.Style.compact.font(for: traitCollection)
        guard let best else {
            captionBody.text = AppLanguage.text("No weighted sets")
            captionSets = []
            captionBody.accessibilityLabel = captionBody.text
            return
        }
        let estimate = SetSummary([.init(weightLb: best.value)])
        let source = SetSummary([best.set.summarySet])
        let text = NSMutableAttributedString(string: "≈ ", attributes: [.font: font, .foregroundColor: SetSummary.mutedColor])
        text.append(estimate.attributedText(font: font))
        text.append(NSAttributedString(string: " est. 1RM · from ", attributes: [.font: font, .foregroundColor: SetSummary.mutedColor]))
        let start = text.length
        text.append(source.attributedText(font: font))
        captionSets = [(best.set, NSRange(location: start, length: text.length - start))]
        captionBody.attributedText = text
        captionBody.accessibilityLabel = "Estimated one-rep max: \(estimate.accessibilityLabel), from \(source.accessibilityLabel)"
    }

    private func updateSetsCaption(_ sets: [HistorySet]) {
        let summary = SetSummary(sets.map(\.summarySet))
        let rendered = summary.rendered(font: SetSummary.Style.compact.font(for: traitCollection))
        captionBody.attributedText = rendered.text
        captionBody.accessibilityLabel = summary.accessibilityLabel
        captionSets = rendered.ranges.count == sets.count ? Array(zip(sets, rendered.ranges)).map { ($0, $1) } : []
    }

    // MARK: - Bar model (mirrors SGym's ProgressChartLayout)

    struct Segment {
        var label: [HistorySet]
        var height: CGFloat
        var colorIndex: Int
        var isRecord: Bool
        /// Set for the 1RM axis: the estimate the bar shows instead of its sets.
        var oneRepMax: Double?
    }

    private func value(_ set: HistorySet) -> Double {
        switch axis {
        case .reps: max(set.reps, 0)
        case .weight: max(set.weight, 0)
        case .oneRepMax: Self.estimatedOneRepMax(set)
        }
    }

    private func maximum() -> Double {
        switch axis {
        case .reps:
            max(sessions.map { $0.sets.reduce(0) { $0 + value($1) } }.max() ?? 0, 1)
        case .weight, .oneRepMax:
            max(sessions.flatMap(\.sets).map(value).max() ?? 0, 1)
        }
    }

    private func isWorse(_ lhs: HistorySet, _ rhs: HistorySet) -> Bool {
        if isTimed {
            return lhs.reps != rhs.reps ? lhs.reps < rhs.reps : lhs.weight < rhs.weight
        }
        return lhs.weight != rhs.weight ? lhs.weight < rhs.weight : lhs.reps < rhs.reps
    }

    private func personalRecordSet() -> (date: Date?, set: HistorySet)? {
        let all = sessions.flatMap { session in session.sets.map { (date: session.date, set: $0) } }
        let ranked = all.filter { isTimed ? $0.set.reps > 0 : $0.set.weight > 0 }
        guard let best = ranked.max(by: { isWorse($0.set, $1.set) }) else { return nil }
        // The first (oldest) session that reached it holds the record.
        return all.first { $0.set == best.set }
    }

    private func personalRecord() -> (sessionID: String, set: HistorySet)? {
        guard let best = personalRecordSet() else { return nil }
        guard let session = sessions.first(where: { $0.sets.contains(best.set) }) else { return nil }
        return (session.id, best.set)
    }

    private func segments(for session: Session, record: (sessionID: String, set: HistorySet)?, maxValue: Double) -> [Segment] {
        func isRecord(_ set: HistorySet) -> Bool {
            record?.sessionID == session.id && record?.set == set
        }
        var raw: [(labels: [HistorySet], value: Double, isRecord: Bool)] = []
        switch axis {
        case .oneRepMax:
            guard let best = bestOneRepMaxSet(session.sets) else { return [] }
            // Dots sit a little lower than bars so the label above the
            // highest one stays inside the chart.
            let height = max(CGFloat(best.value / maxValue) * Self.chartHeight * 0.84, 1)
            return [Segment(
                label: [best.set],
                height: height,
                colorIndex: 0,
                isRecord: oneRepMaxRecordID == session.id,
                oneRepMax: best.value
            )]
        case .reps:
            let sorted = session.sets.sorted { $0.reps != $1.reps ? $0.reps < $1.reps : $0.weight < $1.weight }
            var recordUsed = false
            for set in sorted {
                let marks = !recordUsed && isRecord(set)
                if marks { recordUsed = true }
                raw.append(([set], value(set), marks))
            }
        case .weight:
            let grouped = Dictionary(grouping: session.sets.filter { $0.weight > 0 }, by: \.weight)
                .sorted { $0.key < $1.key }
            var previous = 0.0
            for (weight, sets) in grouped {
                let step = max(weight - previous, 0)
                previous = max(previous, weight)
                guard step > 0 else { continue }
                let labels = sets.sorted { $0.reps > $1.reps }
                raw.append((labels, step, labels.contains(where: isRecord)))
            }
        }
        let total = raw.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }
        let scaledHeight = CGFloat(total / maxValue) * Self.chartHeight
        let totalHeight = axis == .weight && !isTimed ? scaledHeight : max(scaledHeight, 1)
        return raw.enumerated().map { index, item in
            Segment(
                label: item.labels,
                height: CGFloat(item.value / total) * totalHeight,
                colorIndex: index,
                isRecord: item.isRecord
            )
        }
    }

    // MARK: - Formatting

    static func rounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
    }

    static let shortDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    private static let longDate = shortDate

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

/// One session column: stacked segments with in-bar labels and a date below.
private final class BarView: UIControl {
    let session: HistoryChartView.Session
    /// Holds the bar and its labels; a press shrinks it.
    private let column = UIView()
    /// The bar's rounded silhouette. It clips the stacked segments, and its
    /// height springs when the axis changes.
    private let shape = UIView()
    private var segmentViews: [GradientSegmentView] = []
    /// Tops of the segments in column coordinates, bottom segment first.
    private var segmentTops: [CGFloat] = []
    /// Labels and the trophy, over the bar so they can float above it,
    /// each with the index of the segment it belongs to.
    private var overlays: [(view: UIView, segment: Int)] = []
    private var totalHeight: CGFloat = 0
    private var segments: [HistoryChartView.Segment] = []
    private var usesWeightScale = false
    private let dateLabel = UILabel()
    /// A soft highlight across the top of the bar, like light on glass.
    private let sheen = SheenView()
    private let glowHolder = UIView()
    private let track = UIView()
    /// Past bars as real Liquid Glass: one tinted glass shape per set,
    /// unclipped, melting into its neighbors.
    private var liquid: LiquidGlassBar?
    /// Rounder than a plain bar, so it reads as a soft, glossy pill.
    static let cornerRadius: CGFloat = 14
    /// Each set's pill; the bar's outline uses the same radius so the
    /// outer corners match the inner ones.
    static let segmentRadius: CGFloat = 12
    /// The live session's bar sits on Liquid Glass.
    private var glass: GlassBackgroundView?
    /// On the 1RM axis the bar shrinks to a dot at the session's estimate.
    private var isDot = false
    /// The glass bead on the 1RM axis, and the colored dot inside it.
    static let dotSize: CGFloat = 20
    static let dotCore: CGFloat = 9
    private let bead = GlassBackgroundView(shape: .circle)
    /// The picked bar takes this much more room, pushing its neighbors aside.
    static let selectedGrowth: CGFloat = 14
    /// The bar's width now: wider while picked (not on the 1RM axis).
    private var currentWidth = HistoryChartView.barWidth
    private var widthConstraint: NSLayoutConstraint?

    /// The dot's center in bar coordinates, on the 1RM axis.
    var markerPoint: CGPoint? {
        guard isDot else { return nil }
        return column.convert(CGPoint(x: currentWidth / 2, y: HistoryChartView.chartHeight - totalHeight), to: self)
    }

    /// The set under `point` (bar coordinates): the segment there, and the
    /// line of its label when it lists several sets. A press just above a
    /// short bar picks its top segment. Gives the set's text frame, or the
    /// segment's, and the label to dim while the set is lifted out.
    func pick(at point: CGPoint) -> (set: HistorySet, rect: CGRect, label: UILabel?)? {
        let height = HistoryChartView.chartHeight
        guard !segments.isEmpty, point.y < height else { return nil }
        var index = segments.count - 1
        for i in segments.indices {
            let bottom = i == 0 ? height : segmentTops[i - 1]
            if point.y >= segmentTops[i], point.y <= bottom { index = i; break }
        }
        let segment = segments[index]
        guard !segment.label.isEmpty else { return nil }
        let bottom = index == 0 ? height : segmentTops[index - 1]
        var rect = CGRect(x: 0, y: segmentTops[index], width: currentWidth, height: bottom - segmentTops[index])
        let label = overlays.first { $0.segment == index && $0.view is UILabel }?.view as? UILabel
        var line = 0
        if let label {
            let lines = segment.oneRepMax == nil && label.numberOfLines > 1 ? segment.label.count : 1
            let frame = label.frame
            let lineHeight = frame.height / CGFloat(lines)
            line = min(max(Int((point.y - frame.minY) / lineHeight), 0), lines - 1)
            rect = CGRect(x: frame.minX, y: frame.minY + CGFloat(line) * lineHeight, width: frame.width, height: lineHeight)
            // The floating label shows only the heaviest set.
            if label.numberOfLines == 1, segment.oneRepMax == nil, segment.label.count > 1 {
                let best = segment.label.max { $0.weight != $1.weight ? $0.weight < $1.weight : $0.reps < $1.reps }
                return best.map { ($0, column.convert(rect, to: self), label) }
            }
        }
        return (segment.label[min(line, segment.label.count - 1)], column.convert(rect, to: self), label)
    }

    init(session: HistoryChartView.Session, segments: [HistoryChartView.Segment], usesWeightScale: Bool, selected: Bool) {
        self.session = session
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = session.isCurrent ? "Current session" : session.date.map(HistoryChartView.shortDate.string(from:))

        column.isUserInteractionEnabled = false
        column.frame = CGRect(x: 0, y: 0, width: HistoryChartView.barWidth, height: HistoryChartView.chartHeight)
        addSubview(column)
        shape.clipsToBounds = true
        shape.layer.cornerRadius = Self.cornerRadius
        shape.layer.cornerCurve = .continuous
        // Holds just the bar so its soft colored glow doesn't pick up the labels.
        glowHolder.frame = column.bounds
        // A soft full-height track behind the bar, like a gauge.
        track.frame = column.bounds
        track.backgroundColor = UIColor.label.withAlphaComponent(0.05)
        track.layer.cornerRadius = Self.cornerRadius
        track.layer.cornerCurve = .continuous
        track.isHidden = true
        column.addSubview(track)
        if session.isCurrent {
            shape.layer.borderWidth = 1.5
            shape.layer.borderColor = HistoryChartView.stackColors[0].cgColor
            let glass = GlassBackgroundView(shape: .rounded(Self.segmentRadius), tint: HistoryChartView.currentBarGlassTint)
            glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            shape.addSubview(glass)
            self.glass = glass
        }
        bead.alpha = 0
        column.addSubview(bead)
        sheen.layer.cornerRadius = Self.cornerRadius - 3
        sheen.layer.cornerCurve = .continuous
        sheen.isHidden = true
        shape.addSubview(sheen)
        glowHolder.addSubview(shape)
        column.addSubview(glowHolder)
        if HistoryChartView.glassBars {
            liquid = LiquidGlassBar()
            column.addSubview(liquid!)
        }

        dateLabel.text = session.isCurrent ? "Current" : session.date.map(HistoryChartView.shortDate.string(from:))
        dateLabel.font = .systemFont(ofSize: 11, weight: session.isCurrent ? .bold : .regular)
        dateLabel.textColor = session.isCurrent ? .label : .secondaryLabel
        dateLabel.textAlignment = .center
        dateLabel.adjustsFontSizeToFitWidth = true
        dateLabel.minimumScaleFactor = 0.7
        dateLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dateLabel)

        let widthConstraint = widthAnchor.constraint(equalToConstant: HistoryChartView.barWidth)
        self.widthConstraint = widthConstraint
        NSLayoutConstraint.activate([
            widthConstraint,
            dateLabel.topAnchor.constraint(equalTo: topAnchor, constant: HistoryChartView.chartHeight + HistoryChartView.dateLabelGap),
            dateLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            dateLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            dateLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        update(segments, usesWeightScale: usesWeightScale, animated: false)
        setSelected(selected, animated: false)
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Morphs the bar to another axis's segments. The silhouette and each
    /// segment spring to their new heights and colors (segment i becomes
    /// segment i; extra ones grow out of, or collapse into, the bar's top),
    /// and the labels ride along with their segments while they crossfade.
    func update(_ rawSegments: [HistoryChartView.Segment], usesWeightScale: Bool, animated: Bool, delay: TimeInterval = 0) {
        self.usesWeightScale = usesWeightScale
        // Weight bands keep their true heights so each weight ends at the
        // same line in every column; the glass pieces round thin ends instead.
        let segments = usesWeightScale ? rawSegments : Self.keepingRoundEnds(rawSegments)
        let height = HistoryChartView.chartHeight
        let total = segments.reduce(0) { $0 + $1.height }
        let dotNow = segments.count == 1 && segments[0].oneRepMax != nil
        currentWidth = isSelectedBar && !dotNow ? HistoryChartView.barWidth + Self.selectedGrowth : HistoryChartView.barWidth
        let width = currentWidth
        let oldTotal = totalHeight
        let oldTops = segmentTops
        totalHeight = total
        self.segments = segments
        let dot = segments.count == 1 && segments[0].oneRepMax != nil
        isDot = dot
        let dotSize = Self.dotSize

        // Segment frames inside the silhouette, bottom segment first.
        var frames: [CGRect] = []
        if dot {
            let inset = (dotSize - Self.dotCore) / 2
            frames = [CGRect(x: inset, y: inset, width: Self.dotCore, height: Self.dotCore)]
            segmentTops = [height - total - dotSize / 2]
        } else {
            var y = total
            for segment in segments {
                y -= segment.height
                frames.append(CGRect(x: 0, y: y, width: width, height: segment.height))
            }
            segmentTops = frames.map { height - total + $0.minY }
        }
        let shapeFrame = dot
            ? CGRect(x: (width - dotSize) / 2, y: height - total - dotSize / 2, width: dotSize, height: dotSize)
            : CGRect(x: 0, y: height - total, width: width, height: total)

        let collapsed = CGRect(x: 0, y: 0, width: width, height: 0)
        let oldViews = segmentViews
        var views: [GradientSegmentView] = []
        UIView.performWithoutAnimation {
            for index in frames.indices {
                if index < oldViews.count {
                    views.append(oldViews[index])
                } else {
                    // New segments start as a sliver at the old bar's top.
                    let view = GradientSegmentView(frame: animated ? collapsed : frames[index])
                    view.color = color(for: segments[index])
                    shape.insertSubview(view, belowSubview: sheen)
                    views.append(view)
                }
            }
        }
        let leaving = oldViews.dropFirst(frames.count)
        segmentViews = views

        let oldOverlays = overlays
        overlays = makeOverlays(segments, frames: frames, total: total)
        let newOverlays = overlays
        UIView.performWithoutAnimation {
            for overlay in newOverlays { column.addSubview(overlay.view) }
        }

        // A dot is a Liquid Glass bead with the color at its core.
        shape.layer.borderWidth = dot ? 0 : (session.isCurrent ? 1.5 : 0)
        shape.layer.borderColor = HistoryChartView.stackColors[0].cgColor
        let layout = {
            self.widthConstraint?.constant = width
            self.column.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            self.column.center = CGPoint(x: width / 2, y: height / 2)
            self.glowHolder.frame = self.column.bounds
            self.track.frame = self.column.bounds
            self.superview?.layoutIfNeeded()
            self.shape.transform = .identity
            self.shape.frame = shapeFrame
            self.shape.layer.cornerRadius = dot ? dotSize / 2 : Self.segmentRadius
            // The gloss: an inset highlight across the top of the pill.
            self.sheen.frame = CGRect(x: 3, y: 3, width: max(shapeFrame.width - 6, 0), height: max(min(28, shapeFrame.height * 0.45), 0))
            self.sheen.alpha = dot ? 0 : 1
            self.glass?.frame = CGRect(origin: .zero, size: shapeFrame.size)
            self.glass?.alpha = dot ? 0 : 1
            self.bead.transform = .identity
            self.bead.frame = dot ? shapeFrame : CGRect(x: shapeFrame.midX - 1, y: shapeFrame.minY, width: 2, height: 2)
            self.bead.alpha = dot ? 1 : 0
            self.track.alpha = dot ? 0 : 1
            for (index, view) in views.enumerated() {
                view.frame = frames[index]
                view.color = self.color(for: segments[index])
                // The clear Current column still needs a line between set groups.
                view.dividerColor = index > 0 && self.session.isCurrent && !dot
                    ? HistoryChartView.stackColors[0] : nil
                view.layer.cornerRadius = dot ? Self.dotCore / 2 : 0
                view.layer.cornerCurve = .continuous
            }
            for view in leaving { view.frame = collapsed }
            if let liquid = self.liquid {
                let pieces = frames.indices.map { index in
                    (frame: frames[index].offsetBy(dx: shapeFrame.minX, dy: shapeFrame.minY), color: self.color(for: segments[index]))
                }
                liquid.frame = CGRect(x: 0, y: 0, width: width, height: height)
                liquid.update(bar: shapeFrame, items: dot ? [] : pieces)
                self.shape.alpha = dot ? 1 : 0
            }
            self.applySelection()
        }

        guard animated, window != nil else {
            layout()
            leaving.forEach { $0.removeFromSuperview() }
            oldOverlays.forEach { $0.view.removeFromSuperview() }
            return
        }
        guard !UIAccessibility.isReduceMotionEnabled else {
            for overlay in newOverlays { overlay.view.alpha = 0 }
            UIView.animate(withDuration: 0.22, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                layout()
                for overlay in oldOverlays { overlay.view.alpha = 0 }
                for overlay in newOverlays { overlay.view.alpha = 1 }
            }, completion: { _ in
                leaving.forEach { $0.removeFromSuperview() }
                oldOverlays.forEach { $0.view.removeFromSuperview() }
            })
            return
        }

        // How far a segment's top travels; a segment without a counterpart
        // tracks the bar's top.
        let oldBarTop = height - oldTotal
        let newBarTop = height - total
        func oldTop(_ index: Int) -> CGFloat { index < oldTops.count ? oldTops[index] : oldBarTop }
        func newTop(_ index: Int) -> CGFloat { index < segmentTops.count ? segmentTops[index] : newBarTop }

        for overlay in newOverlays {
            overlay.view.alpha = 0
            overlay.view.transform = CGAffineTransform(translationX: 0, y: oldTop(overlay.segment) - newTop(overlay.segment))
        }
        let spring = { (animations: @escaping () -> Void, completion: ((Bool) -> Void)?) in
            UIView.animate(
                withDuration: 0.56, delay: delay,
                usingSpringWithDamping: 0.74, initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction],
                animations: animations, completion: completion
            )
        }
        spring({
            layout()
            for overlay in newOverlays { overlay.view.transform = .identity }
            for overlay in oldOverlays {
                overlay.view.transform = CGAffineTransform(translationX: 0, y: newTop(overlay.segment) - oldTop(overlay.segment))
            }
        }, { _ in
            leaving.forEach { $0.removeFromSuperview() }
            oldOverlays.forEach { $0.view.removeFromSuperview() }
        })
        // Old labels hand off to the new ones partway through the move.
        // They don't overlap, so two labels never read as one mid-switch.
        UIView.animate(withDuration: 0.1, delay: delay, options: [.curveEaseIn, .allowUserInteraction], animations: {
            for overlay in oldOverlays { overlay.view.alpha = 0 }
        })
        UIView.animate(withDuration: 0.22, delay: delay + 0.1, options: [.curveEaseOut, .allowUserInteraction], animations: {
            for overlay in newOverlays { overlay.view.alpha = 1 }
        })
    }

    /// The bar's top and bottom sets carry its rounded corners, which a
    /// sliver can't hold. A thin end set borrows height from the tallest
    /// set in the bar (the total stays the same), so the bar keeps its full
    /// rounding instead of going square at the top.
    private static func keepingRoundEnds(_ segments: [HistoryChartView.Segment]) -> [HistoryChartView.Segment] {
        guard segments.count > 1 else { return segments }
        var result = segments
        let minimum = segmentRadius * 2
        let last = result.count - 1
        for end in [last, 0] {
            let need = minimum - result[end].height
            guard need > 0, let donor = result.indices.filter({ $0 != end }).max(by: { result[$0].height < result[$1].height }) else { continue }
            let floor: CGFloat = donor == 0 || donor == last ? minimum : 4
            let give = min(need, max(result[donor].height - floor, 0))
            result[donor].height -= give
            result[end].height += give
        }
        return result
    }

    private func color(for segment: HistoryChartView.Segment) -> UIColor {
        if session.isCurrent {
            if isDot { return HistoryChartView.stackColors[0] }
            return HistoryChartView.currentBarFill
        }
        let base: UIColor
        if segment.isRecord {
            base = HistoryChartView.recordColor
        } else {
            let colors = HistoryChartView.stackColors
            base = colors[min(segment.colorIndex, colors.count - 1)]
        }
        // On glass the sets are a translucent tint, so the glass shows through.
        return base
    }

    /// In-bar labels, a floating label for a short top segment, and the trophy,
    /// in column coordinates.
    private func makeOverlays(_ segments: [HistoryChartView.Segment], frames: [CGRect], total: CGFloat) -> [(view: UIView, segment: Int)] {
        let width = currentWidth
        let height = HistoryChartView.chartHeight
        let blue = HistoryChartView.stackColors[0]
        let currentLabel = HistoryChartView.currentBarLabelColor
        var result: [(view: UIView, segment: Int)] = []
        var floatsLabel = false
        if isDot, let segment = segments.first {
            // The estimate floats just above its dot.
            let color = segment.isRecord ? UIColor.label : (session.isCurrent ? currentLabel : UIColor.label.withAlphaComponent(0.8))
            let label = makeLabel(segment.label, oneRepMax: segment.oneRepMax, color: color)
            if segment.isRecord { markRecord(label) }
            label.frame = CGRect(x: -12, y: height - total - Self.dotSize / 2 - 20, width: width + 24, height: 16)
            return [(label, 0)]
        }
        for (index, segment) in segments.enumerated() {
            let frame = frames[index].offsetBy(dx: 0, dy: height - total)
            let isTop = index == segments.count - 1
            let lineCount = CGFloat(segment.label.count)
            if segment.height >= (segment.oneRepMax == nil ? lineCount : 1) * 14 + 8 {
                let label = makeLabel(
                    segment.label,
                    oneRepMax: segment.oneRepMax,
                    color: labelColor(for: segment)
                )
                let size = label.sizeThatFits(CGSize(width: width - 4, height: segment.height))
                let labelTop = frame.minY + (usesWeightScale ? 6 : 8)
                let pinsTop = usesWeightScale || segment.height >= 33
                label.frame = CGRect(
                    x: 2,
                    y: pinsTop ? labelTop : frame.midY - size.height / 2,
                    width: width - 4,
                    height: min(size.height, segment.height)
                )
                result.append((label, index))
            } else if isTop, segment.height > 0, let best = segment.label.max(by: { $0.weight != $1.weight ? $0.weight < $1.weight : $0.reps < $1.reps }) {
                // Too short to hold its label: float the heaviest set above the bar.
                floatsLabel = true
                let label = makeLabel([best], oneRepMax: segment.oneRepMax, color: usesWeightScale ? .label : blue)
                if usesWeightScale, segment.isRecord, !session.isCurrent { markRecord(label) }
                let overhang: CGFloat = usesWeightScale ? 0 : 12
                label.frame = CGRect(x: -overhang, y: frame.minY - 20, width: width + 2 * overhang, height: 16)
                result.append((label, index))
            }
        }
        if !session.isCurrent, !floatsLabel, segments.contains(where: \.isRecord), total > 0, total < height - 16 {
            let trophy = UIImageView(image: UIImage(systemName: "trophy.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
            trophy.tintColor = HistoryChartView.recordTint
            trophy.contentMode = .center
            trophy.frame = CGRect(x: 0, y: height - total - 18, width: width, height: 14)
            result.append((trophy, segments.count - 1))
        }
        return result
    }

    private func labelColor(for segment: HistoryChartView.Segment) -> UIColor {
        if session.isCurrent { return HistoryChartView.currentBarLabelColor }
        return segment.isRecord ? UIColor.label.withAlphaComponent(0.82) : UIColor.white.withAlphaComponent(0.94)
    }

    private func markRecord(_ label: UILabel) {
        guard let text = label.attributedText,
              let icon = UIImage(systemName: "trophy.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)) else { return }
        let trophy = NSTextAttachment(image: icon.withTintColor(HistoryChartView.recordTint, renderingMode: .alwaysOriginal))
        let marked = NSMutableAttributedString(attachment: trophy)
        marked.append(NSAttributedString(string: " "))
        marked.append(text)
        label.attributedText = marked
    }

    private func makeLabel(_ sets: [HistorySet], oneRepMax: Double? = nil, color: UIColor) -> UILabel {
        let label = UILabel()
        label.numberOfLines = oneRepMax == nil ? sets.count : 1
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.62
        let font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        let values = oneRepMax.map { [SetSummary.Set(weightLb: $0)] } ?? sets.map { set in
            var value = set.summarySet
            // Keep the time on the bar; the caption has room for quality, effort and distance.
            value.percent = nil
            if value.minutes != nil { value.miles = nil }
            return value
        }
        let summary = SetSummary(values)
        label.attributedText = summary.attributedText(font: font, color: color, muted: color.withAlphaComponent(0.65), separator: "\n")
        label.accessibilityLabel = summary.accessibilityLabel
        return label
    }

    func setSelected(_ selected: Bool, animated: Bool) {
        accessibilityTraits = selected ? [.button, .selected] : .button
        isSelectedBar = selected
        let changes = {
            self.applySelection()
            self.layoutWidth()
            self.superview?.layoutIfNeeded()
        }
        if animated, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(springDuration: 0.38, bounce: 0.35, options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
        } else {
            changes()
        }
    }

    private var isSelectedBar = false

    private func applySelection() {
        if isDot {
            // Dots stay solid; the picked one grows a little instead.
            alpha = 1
            transform = .identity
            glowHolder.layer.shadowOpacity = 0
            let grow = isSelectedBar ? CGAffineTransform(scaleX: 1.25, y: 1.25) : .identity
            shape.transform = grow
            bead.transform = grow
        } else {
            // Every bar stays fully bright; the picked one takes more room
            // (see layoutWidth), so its neighbors slide aside.
            alpha = 1
            transform = .identity
            shape.transform = .identity
            bead.transform = .identity
        }
    }

    /// Resizes the bar and everything in it to the picked or plain width.
    private func layoutWidth() {
        let width = isSelectedBar && !isDot ? HistoryChartView.barWidth + Self.selectedGrowth : HistoryChartView.barWidth
        currentWidth = width
        widthConstraint?.constant = width
        let height = HistoryChartView.chartHeight
        column.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        column.center = CGPoint(x: width / 2, y: height / 2)
        glowHolder.frame = column.bounds
        track.frame = column.bounds
        for overlay in overlays { overlay.view.center.x = width / 2 }
        bead.center.x = width / 2
        if isDot {
            shape.center.x = width / 2
            return
        }
        var shapeFrame = shape.frame
        shapeFrame.origin.x = 0
        shapeFrame.size.width = width
        shape.frame = shapeFrame
        glass?.frame = CGRect(origin: .zero, size: shapeFrame.size)
        for view in segmentViews { view.frame.size.width = width }
        if let liquid {
            liquid.frame = column.bounds
            let pieces = segmentViews.indices.compactMap { index -> (frame: CGRect, color: UIColor)? in
                guard index < segments.count else { return nil }
                return (segmentViews[index].frame.offsetBy(dx: shapeFrame.minX, dy: shapeFrame.minY), color(for: segments[index]))
            }
            liquid.update(bar: shapeFrame, items: pieces)
        }
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.column.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
            }
        }
    }
}

/// A bar segment: its color as a very gentle top-to-bottom gradient, just
/// enough depth that the bar doesn't read as a flat block.
private final class GradientSegmentView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var gradient: CAGradientLayer { layer as! CAGradientLayer }

    var color: UIColor = .clear {
        didSet { applyColor() }
    }
    var dividerColor: UIColor? {
        didSet {
            divider.backgroundColor = dividerColor
            divider.isHidden = dividerColor == nil
        }
    }
    private let divider = UIView()

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = min(bounds.height, 1 / max(1, traitCollection.displayScale))
        divider.frame = CGRect(x: 0, y: bounds.height - height, width: bounds.width, height: height)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
        divider.isHidden = true
        addSubview(divider)
        applyColor()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyColor()
    }

    private func applyColor() {
        let base = color.resolvedColor(with: traitCollection)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard base.getRed(&r, green: &g, blue: &b, alpha: &a), a > 0 else {
            gradient.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor]
            return
        }
        let light = UIColor(red: r + (1 - r) * 0.07, green: g + (1 - g) * 0.07, blue: b + (1 - b) * 0.07, alpha: a)
        let deep = UIColor(red: r * 0.96, green: g * 0.96, blue: b * 0.96, alpha: a)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = [light.cgColor, deep.cgColor]
        CATransaction.commit()
    }
}

/// White fading to clear: the glassy highlight across a bar's top.
private final class SheenView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let gradient = layer as! CAGradientLayer
        gradient.colors = [UIColor.white.withAlphaComponent(0.38).cgColor, UIColor.white.withAlphaComponent(0).cgColor]
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
    }

    required init?(coder: NSCoder) {
        nil
    }
}

/// The 1RM axis: a smooth line through each session's dot with a soft
/// gradient fill down to the baseline. It draws itself in left to right.
private final class TrendView: UIView {
    private let line = CAShapeLayer()
    private let fill = CAGradientLayer()
    private let fillMask = CAShapeLayer()
    private var points: [CGPoint] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        fill.mask = fillMask
        fill.startPoint = CGPoint(x: 0.5, y: 0)
        fill.endPoint = CGPoint(x: 0.5, y: 1)
        layer.addSublayer(fill)
        line.fillColor = nil
        line.lineWidth = 3
        line.lineCap = .round
        line.lineJoin = .round
        layer.addSublayer(line)
        applyColors()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyColors()
    }

    private func applyColors() {
        let blue = HistoryChartView.stackColors[1].resolvedColor(with: traitCollection)
        line.strokeColor = blue.cgColor
        fill.colors = [blue.withAlphaComponent(0.24).cgColor, blue.withAlphaComponent(0.08).cgColor, blue.withAlphaComponent(0).cgColor]
        fill.locations = [0, 0.6, 1]
    }

    func setPoints(_ points: [CGPoint], baseline: CGFloat, animated: Bool) {
        let wasShown = !self.points.isEmpty
        self.points = points
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The fill runs from the highest dot down to the baseline, where it
        // has faded out completely.
        let top = points.map(\.y).min() ?? 0
        fill.frame = CGRect(x: 0, y: top, width: bounds.width, height: max(baseline - top, 1))
        guard points.count > 1 else {
            CATransaction.commit()
            hide(animated: animated)
            return
        }
        let path = UIBezierPath()
        path.move(to: points[0])
        for (previous, point) in zip(points, points.dropFirst()) {
            let midX = (previous.x + point.x) / 2
            path.addCurve(to: point, controlPoint1: CGPoint(x: midX, y: previous.y), controlPoint2: CGPoint(x: midX, y: point.y))
        }
        line.path = path.cgPath
        let area = path.copy() as! UIBezierPath
        area.addLine(to: CGPoint(x: points[points.count - 1].x, y: baseline))
        area.addLine(to: CGPoint(x: points[0].x, y: baseline))
        area.close()
        fillMask.path = area.cgPath
        fillMask.frame = CGRect(x: 0, y: -top, width: bounds.width, height: bounds.height)
        CATransaction.commit()
        guard animated, !wasShown, !UIAccessibility.isReduceMotionEnabled else {
            line.opacity = 1
            fill.opacity = 1
            line.removeAllAnimations()
            return
        }
        // Wait for the bars to settle into dots, then draw in.
        line.opacity = 1
        fill.opacity = 1
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.beginTime = CACurrentMediaTime() + 0.22
        draw.duration = 0.55
        draw.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        draw.fillMode = .backwards
        line.add(draw, forKey: "draw")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = CACurrentMediaTime() + 0.35
        fade.duration = 0.45
        fade.fillMode = .backwards
        fill.add(fade, forKey: "fade")
    }

    private func hide(animated: Bool) {
        guard animated, line.opacity > 0 else {
            line.opacity = 0
            fill.opacity = 0
            return
        }
        for layer in [line, fill] as [CALayer] {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = layer.presentation()?.opacity ?? 1
            fade.toValue = 0
            fade.duration = 0.15
            layer.add(fade, forKey: "hide")
            layer.opacity = 0
        }
    }
}

/// Faint dotted horizontal guides behind the chart: the top, two thirds
/// and the baseline.
private final class DottedGridView: UIView {
    private let lines = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        lines.fillColor = nil
        lines.lineWidth = 1.5
        lines.lineCap = .round
        lines.lineDashPattern = [0.01, 5]
        layer.addSublayer(lines)
        applyColors()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        lines.frame = bounds
        let path = UIBezierPath()
        for fraction in [0, 1.0 / 3, 2.0 / 3, 1] as [CGFloat] {
            let y = (bounds.height * fraction).rounded() + (fraction == 0 ? 1 : (fraction == 1 ? -1 : 0))
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: bounds.width, y: y))
        }
        lines.path = path.cgPath
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyColors()
    }

    private func applyColors() {
        lines.strokeColor = UIColor.label.withAlphaComponent(0.16).resolvedColor(with: traitCollection).cgColor
    }
}

/// A bar built from Liquid Glass: each set is a glass piece tinted with
/// its color, stacked flush with square inner corners, so together they
/// read as one bar that changes color at each set. Only the bar's outer
/// corners are rounded. Nothing above the glass clips it, so the material
/// keeps its edges, highlights and lensing. Before iOS 26 it falls back to
/// solid bands in a rounded bar.
private final class LiquidGlassBar: UIView {
    /// Holds the flush pieces, unclipped so each stays real glass.
    private let holder = UIView()
    private var pieces: [UIView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        addSubview(holder)
        if #unavailable(iOS 26.0) {
            holder.clipsToBounds = true
            holder.layer.cornerRadius = 12
            holder.layer.cornerCurve = .continuous
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// `bar` is the whole bar in this view's coordinates; each item is a
    /// set's band, in the same coordinates, bottom set first.
    func update(bar: CGRect, items: [(frame: CGRect, color: UIColor)]) {
        holder.isHidden = items.isEmpty
        holder.frame = bar
        while pieces.count < items.count {
            let piece: UIView
            if #available(iOS 26.0, *) {
                piece = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            } else {
                piece = UIView()
            }
            holder.addSubview(piece)
            pieces.append(piece)
        }
        let radius: CGFloat = 12
        for (index, piece) in pieces.enumerated() {
            piece.isHidden = index >= items.count
            guard index < items.count else { continue }
            piece.frame = items[index].frame.offsetBy(dx: -bar.minX, dy: -bar.minY)
            let color = items[index].color
            if #available(iOS 26.0, *), let glass = piece as? UIVisualEffectView {
                // A clear color (the live session) is untinted glass.
                let tint: UIColor? = color.cgColor.alpha == 0 ? nil : color.withAlphaComponent(0.75)
                if (glass.effect as? UIGlassEffect)?.tintColor != tint {
                    let effect = UIGlassEffect(style: .regular)
                    effect.tintColor = tint
                    glass.effect = effect
                }
                // A thin end band can't hold the full radius; round it as far as it can.
                let fit = min(radius, piece.frame.height / (items.count == 1 ? 2 : 1))
                let top: CGFloat = index == items.count - 1 ? fit : 0
                let bottom: CGFloat = index == 0 ? fit : 0
                glass.cornerConfiguration = .corners(
                    topLeftRadius: .fixed(top), topRightRadius: .fixed(top),
                    bottomLeftRadius: .fixed(bottom), bottomRightRadius: .fixed(bottom)
                )
            } else {
                piece.backgroundColor = color
            }
        }
    }
}
