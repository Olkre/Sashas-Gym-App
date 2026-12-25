// Reused from ios/FastGym/HistoryChartView.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// Exercise history chart, ported from SGym's `ProgressChartView`: one stacked
/// bar per session that scrolls sideways, a Reps/Weight/1RM switch, a live
/// "Current" bar for this session, and a tap-to-inspect caption.
final class FWHistoryChartView: UIView {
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
        var sets: [FWHistorySet]
        var isCurrent: Bool
    }

    /// Sessions oldest first; the current session (if any) comes last.
    private var sessions: [Session] = []
    private var history: [FWHistorySession] = []
    private var currentSets: [FWHistorySet] = []
    private var kind = "strength"
    private var axis: Axis = .weight
    private var userPickedAxis = false
    private var selectedID: String?
    private var oneRepMaxRecordID: String?

    /// Reps/Weight/1RM switch. The page shows it beside its "Previously" title.
    let axisControl = UISegmentedControl()
    private let scroll = UIScrollView()
    private let barsStack = UIStackView()
    private let captionTitle = UILabel()
    private let captionDetail = UILabel()
    private let captionBody = UILabel()
    private let emptyLabel = UILabel()

    static let barWidth: CGFloat = 56
    static let barSpacing: CGFloat = 10
    static let chartHeight: CGFloat = 200
    /// The chart spans the page; bars and caption keep SGym's 30 pt inset.
    static let sideInset: CGFloat = 30
    static let stackColors: [UIColor] = [
        UIColor(red: 0.14, green: 0.39, blue: 0.94, alpha: 1),
        UIColor(red: 0.21, green: 0.52, blue: 0.98, alpha: 1),
        UIColor(red: 0.34, green: 0.65, blue: 1, alpha: 1),
        UIColor(red: 0.52, green: 0.76, blue: 1, alpha: 1),
    ]
    static let recordColor = UIColor(red: 1, green: 0.68, blue: 0.18, alpha: 1)

    override init(frame: CGRect) {
        super.init(frame: frame)
        axisControl.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            self.userPickedAxis = true
            self.axis = self.axisForSelectedSegment()
            self.rebuild(scrollToEnd: false)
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
        scroll.addSubview(barsStack)
        let deselect = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped))
        deselect.cancelsTouchesInView = false
        scroll.addGestureRecognizer(deselect)

        emptyLabel.text = "No earlier sessions"
        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(emptyLabel)

        captionTitle.font = .systemFont(ofSize: 14, weight: .semibold)
        captionDetail.font = .systemFont(ofSize: 12, weight: .medium)
        captionDetail.textColor = .secondaryLabel
        captionBody.font = .systemFont(ofSize: 13.5, weight: .semibold)
        captionBody.numberOfLines = 2
        captionBody.adjustsFontSizeToFitWidth = true
        captionBody.minimumScaleFactor = 0.72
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
            scroll.heightAnchor.constraint(equalToConstant: Self.chartHeight + 44),
            caption.heightAnchor.constraint(greaterThanOrEqualToConstant: 42),
            barsStack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
            barsStack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            barsStack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            barsStack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            barsStack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor, constant: -24),
            barsStack.widthAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * Self.sideInset),
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor),
        ])
        configureAxisControl()
        rebuild(scrollToEnd: true)
    }

    required init?(coder: NSCoder) {
        nil
    }

    // MARK: - Data

    /// Earlier sessions, newest first, as `NativeWorkoutAdapter.loadHistory` returns them.
    func setHistory(_ newestFirst: [FWHistorySession], kind: String) {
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
    func setCurrent(_ sets: [FWHistorySet]) {
        guard sets != currentSets else { return }
        let wasEmpty = currentSets.isEmpty
        currentSets = sets
        if wasEmpty, !sets.isEmpty { selectedID = Self.currentID }
        UIView.performWithoutAnimation {
            rebuild(scrollToEnd: wasEmpty != sets.isEmpty)
            layoutIfNeeded()
        }
        guard wasEmpty, !sets.isEmpty, window != nil, !UIAccessibility.isReduceMotionEnabled,
              let current = barsStack.arrangedSubviews.last(where: { ($0 as? FWBarView)?.session.id == Self.currentID }) else { return }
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
        didSet { emptyLabel.isHidden = !sessions.isEmpty || isLoading }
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
    static func estimatedOneRepMax(_ set: FWHistorySet) -> Double {
        guard set.weight > 0, set.reps > 0 else { return 0 }
        if set.reps <= 1 { return set.weight }
        return set.weight * (1 + set.reps / 30)
    }

    /// The session's set with the highest estimated 1RM.
    private func bestOneRepMaxSet(_ sets: [FWHistorySet]) -> (set: FWHistorySet, value: Double)? {
        let best = sets.map { (set: $0, value: Self.estimatedOneRepMax($0)) }
            .filter { $0.value > 0 }
            .max { $0.value < $1.value }
        return best
    }

    /// The first (oldest) session that reached the highest estimated 1RM.
    private func oneRepMaxRecord() -> (session: Session, set: FWHistorySet, value: Double)? {
        var record: (session: Session, set: FWHistorySet, value: Double)?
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

    private func rebuild(scrollToEnd: Bool) {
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

        barsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // Leading filler keeps a short history right-aligned, like SGym.
        let filler = UIView()
        filler.setContentHuggingPriority(.defaultLow, for: .horizontal)
        barsStack.addArrangedSubview(filler)
        let record = personalRecord()
        oneRepMaxRecordID = axis == .oneRepMax ? oneRepMaxRecord()?.session.id : nil
        let maxValue = maximum()
        for session in sessions {
            let bar = FWBarView(
                session: session,
                segments: segments(for: session, record: record, maxValue: maxValue),
                kind: kind,
                selected: session.id == selectedID
            )
            bar.addAction(UIAction { [weak self] _ in self?.select(session.id) }, for: .touchUpInside)
            barsStack.addArrangedSubview(bar)
        }
        emptyLabel.isHidden = !sessions.isEmpty || isLoading
        updateCaption()
        if scrollToEnd {
            layoutIfNeeded()
            scrollToNewest()
        }
    }

    override func layoutSubviews() {
        let before = scroll.bounds.width
        super.layoutSubviews()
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
        for case let bar as FWBarView in barsStack.arrangedSubviews {
            bar.setSelected(bar.session.id == selectedID, animated: true)
        }
        updateCaption()
    }

    @objc private func backgroundTapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: barsStack)
        guard selectedID != nil,
              !barsStack.arrangedSubviews.contains(where: { $0 is FWBarView && $0.frame.contains(point) }) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        selectedID = nil
        for case let bar as FWBarView in barsStack.arrangedSubviews {
            bar.setSelected(false, animated: true)
        }
        updateCaption()
    }

    private func updateCaption() {
        if let selectedID, let session = sessions.first(where: { $0.id == selectedID }) {
            captionTitle.text = session.isCurrent ? "Now" : session.date.map(Self.longDate.string(from:)) ?? ""
            captionDetail.text = session.isCurrent ? "Current session" : relative(session.date)
            if axis == .oneRepMax {
                captionBody.attributedText = oneRepMaxText(bestOneRepMaxSet(session.sets))
            } else {
                captionBody.attributedText = setsText(session.sets)
            }
        } else if axis == .oneRepMax, let record = oneRepMaxRecord() {
            captionTitle.text = "Best estimated 1RM"
            captionDetail.text = relative(record.session.date)
            captionBody.attributedText = oneRepMaxText((record.set, record.value))
        } else if let record = personalRecordSet() {
            captionTitle.text = "Personal record"
            captionDetail.text = relative(record.date)
            captionBody.attributedText = setsText([record.set])
        } else {
            captionTitle.text = nil
            captionDetail.text = nil
            captionBody.attributedText = nil
        }
        accessibilityLabel = [captionTitle.text, captionDetail.text, captionBody.attributedText?.string]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private func relative(_ date: Date?) -> String {
        guard let date else { return "" }
        return Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    /// "≈ 187 lb est. 1RM  •  from 8 @ 150 lb".
    private func oneRepMaxText(_ best: (set: FWHistorySet, value: Double)?) -> NSAttributedString {
        let base = UIColor.label.withAlphaComponent(0.82)
        let dim = UIColor.label.withAlphaComponent(0.41)
        guard let best else {
            return NSAttributedString(string: "No weighted sets", attributes: [.foregroundColor: dim])
        }
        let text = NSMutableAttributedString()
        let pieces: [(String, Bool)] = [("≈ ", false), (FWFormat.load(best.value.rounded()), true), (" lb est. 1RM", false), ("  •  from ", false)]
            + Self.parts(best.set, kind: kind)
        for (part, primary) in pieces {
            text.append(NSAttributedString(string: part, attributes: [.foregroundColor: primary ? base : dim]))
        }
        return text
    }

    private func setsText(_ sets: [FWHistorySet]) -> NSAttributedString {
        let base = UIColor.label.withAlphaComponent(0.82)
        let dim = UIColor.label.withAlphaComponent(0.41)
        let text = NSMutableAttributedString()
        for (index, set) in sets.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "  •  ", attributes: [.foregroundColor: dim])) }
            for (part, primary) in Self.parts(set, kind: kind) {
                text.append(NSAttributedString(string: part, attributes: [.foregroundColor: primary ? base : dim]))
            }
        }
        return text
    }

    /// "8" "@" "135" "lb" style pieces; true marks the numbers.
    static func parts(_ set: FWHistorySet, kind: String) -> [(String, Bool)] {
        switch kind {
        case "holds":
            return [("\(Int(set.reps.rounded()))s", true)]
                + (set.weight > 0 ? [("  •  ", false), ("\(Int(set.weight.rounded()))", true), ("%", false)] : [])
        case "cardio":
            return [("\(FWFormat.load(set.reps))", true), (" min", false)]
                + (set.weight > 0 ? [("  •  ", false), (FWFormat.load(set.weight), true), (" mi", false)] : [])
        case "activity":
            return [("\(FWFormat.load(set.reps))", true), (" min", false)]
                + (set.weight > 0 ? [("  •  ", false), ("\(Int(set.weight.rounded()))", true), ("%", false)] : [])
        default:
            return [("\(Int(set.reps.rounded()))", true), (" @ ", false), (FWFormat.load(set.weight), true), (" lb", false)]
        }
    }

    // MARK: - Bar model (mirrors SGym's ProgressChartLayout)

    struct Segment {
        var label: [FWHistorySet]
        var height: CGFloat
        var colorIndex: Int
        var isRecord: Bool
        /// Set for the 1RM axis: the estimate the bar shows instead of its sets.
        var oneRepMax: Double?
    }

    private func value(_ set: FWHistorySet) -> Double {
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

    private func isWorse(_ lhs: FWHistorySet, _ rhs: FWHistorySet) -> Bool {
        if isTimed {
            return lhs.reps != rhs.reps ? lhs.reps < rhs.reps : lhs.weight < rhs.weight
        }
        return lhs.weight != rhs.weight ? lhs.weight < rhs.weight : lhs.reps < rhs.reps
    }

    private func personalRecordSet() -> (date: Date?, set: FWHistorySet)? {
        let all = sessions.flatMap { session in session.sets.map { (date: session.date, set: $0) } }
        let ranked = all.filter { isTimed ? $0.set.reps > 0 : $0.set.weight > 0 }
        guard let best = ranked.max(by: { isWorse($0.set, $1.set) }) else { return nil }
        // The first (oldest) session that reached it holds the record.
        return all.first { $0.set == best.set }
    }

    private func personalRecord() -> (sessionID: String, set: FWHistorySet)? {
        guard let best = personalRecordSet() else { return nil }
        guard let session = sessions.first(where: { $0.sets.contains(best.set) }) else { return nil }
        return (session.id, best.set)
    }

    private func segments(for session: Session, record: (sessionID: String, set: FWHistorySet)?, maxValue: Double) -> [Segment] {
        func isRecord(_ set: FWHistorySet) -> Bool {
            record?.sessionID == session.id && record?.set == set
        }
        var raw: [(labels: [FWHistorySet], value: Double, isRecord: Bool)] = []
        switch axis {
        case .oneRepMax:
            guard let best = bestOneRepMaxSet(session.sets) else { return [] }
            let height = max(CGFloat(best.value / maxValue) * Self.chartHeight, 1)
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
        let totalHeight = max(CGFloat(total / maxValue) * Self.chartHeight, 1)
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

    static func fwRounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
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
private final class FWBarView: UIControl {
    let session: FWHistoryChartView.Session
    private let kind: String
    private let column = UIView()
    private let dateLabel = UILabel()

    init(session: FWHistoryChartView.Session, segments: [FWHistoryChartView.Segment], kind: String, selected: Bool) {
        self.session = session
        self.kind = kind
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = session.isCurrent ? "Current session" : session.date.map(FWHistoryChartView.shortDate.string(from:))

        column.isUserInteractionEnabled = false
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)

        dateLabel.text = session.isCurrent ? "Current" : session.date.map(FWHistoryChartView.shortDate.string(from:))
        dateLabel.font = .systemFont(ofSize: 11, weight: session.isCurrent ? .bold : .regular)
        dateLabel.textColor = session.isCurrent ? .label : .secondaryLabel
        dateLabel.textAlignment = .center
        dateLabel.adjustsFontSizeToFitWidth = true
        dateLabel.minimumScaleFactor = 0.7
        dateLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dateLabel)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: FWHistoryChartView.barWidth),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.heightAnchor.constraint(equalToConstant: FWHistoryChartView.chartHeight),
            dateLabel.topAnchor.constraint(equalTo: column.bottomAnchor, constant: 2),
            dateLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            dateLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            dateLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        build(segments)
        setSelected(selected, animated: false)
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func build(_ segments: [FWHistoryChartView.Segment]) {
        let width = FWHistoryChartView.barWidth
        let height = FWHistoryChartView.chartHeight
        let blue = FWHistoryChartView.stackColors[0]
        let record = FWHistoryChartView.recordColor
        var y = height
        var floatsLabel = false
        let totalHeight = segments.reduce(0) { $0 + $1.height }
        for (index, segment) in segments.enumerated() {
            y -= segment.height
            let frame = CGRect(x: 0, y: y, width: width, height: segment.height)
            let isTop = index == segments.count - 1
            let isBottom = index == 0
            let path = UIBezierPath(
                roundedRect: frame,
                byRoundingCorners: (isTop ? UIRectCorner([.topLeft, .topRight]) : UIRectCorner()).union(isBottom ? [.bottomLeft, .bottomRight] : []),
                cornerRadii: CGSize(width: isTop ? 10 : 8, height: isTop ? 10 : 8)
            )
            let shape = CAShapeLayer()
            shape.path = path.cgPath
            if session.isCurrent {
                shape.fillColor = UIColor.clear.cgColor
            } else if segment.isRecord {
                shape.fillColor = record.cgColor
            } else {
                let colors = FWHistoryChartView.stackColors
                shape.fillColor = colors[min(segment.colorIndex, colors.count - 1)].cgColor
            }
            column.layer.addSublayer(shape)
            if session.isCurrent, !isBottom {
                let divider = CALayer()
                divider.backgroundColor = blue.cgColor
                divider.frame = CGRect(x: 0, y: frame.maxY - 0.75, width: width, height: 1.5)
                column.layer.addSublayer(divider)
            }

            let lineCount = CGFloat(segment.label.count)
            if segment.height >= (segment.oneRepMax == nil ? lineCount : 1) * 14 + 8 {
                let label = makeLabel(segment.label, oneRepMax: segment.oneRepMax, color: session.isCurrent ? blue : (segment.isRecord ? UIColor.label.withAlphaComponent(0.82) : UIColor.white.withAlphaComponent(0.94)))
                let pinsTop = segment.height >= 33
                let size = label.sizeThatFits(CGSize(width: width - 4, height: segment.height))
                label.frame = CGRect(
                    x: 2,
                    y: pinsTop ? frame.minY + 8 : frame.midY - size.height / 2,
                    width: width - 4,
                    height: min(size.height, segment.height)
                )
                column.addSubview(label)
            } else if isTop, segment.height > 0, let best = segment.label.max(by: { $0.weight != $1.weight ? $0.weight < $1.weight : $0.reps < $1.reps }) {
                // Too short to hold its label: float the heaviest set above the bar.
                floatsLabel = true
                let label = makeLabel([best], oneRepMax: segment.oneRepMax, color: blue)
                label.frame = CGRect(x: -12, y: frame.minY - 20, width: width + 24, height: 16)
                column.addSubview(label)
            }
        }
        if session.isCurrent, totalHeight > 0 {
            let outline = CAShapeLayer()
            outline.path = UIBezierPath(
                roundedRect: CGRect(x: 0.75, y: height - totalHeight + 0.75, width: width - 1.5, height: max(totalHeight - 1.5, 0)),
                cornerRadius: 10
            ).cgPath
            outline.fillColor = UIColor.clear.cgColor
            outline.strokeColor = blue.cgColor
            outline.lineWidth = 1.5
            column.layer.addSublayer(outline)
        }
        if !session.isCurrent, segments.contains(where: \.isRecord), totalHeight > 0, totalHeight < height - 16 {
            let trophy = UIImageView(image: UIImage(systemName: "trophy.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
            trophy.tintColor = record
            trophy.contentMode = .center
            trophy.frame = CGRect(x: 0, y: height - totalHeight - 18, width: width, height: 14)
            if !floatsLabel { column.addSubview(trophy) }
        }
    }

    private func makeLabel(_ sets: [FWHistorySet], oneRepMax: Double? = nil, color: UIColor) -> UILabel {
        let label = UILabel()
        label.numberOfLines = oneRepMax == nil ? sets.count : 1
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.62
        let font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        let text = NSMutableAttributedString()
        for (index, set) in (oneRepMax == nil ? sets : [sets[0]]).enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "\n")) }
            let parts: [(String, CGFloat)] = if let oneRepMax {
                [(FWFormat.load(oneRepMax.rounded()), 1), ("lb", 0.64)]
            } else { switch kind {
            case "holds": [("\(Int(set.reps.rounded()))", 1), ("s", 0.64)]
            case "cardio", "activity": [(FWFormat.load(set.reps), 1), ("m", 0.64)]
            default: [("\(Int(set.reps.rounded()))", 1), ("@", 0.72), (FWFormat.load(set.weight), 1), ("lb", 0.64)]
            } }
            for (part, alpha) in parts {
                text.append(NSAttributedString(string: part, attributes: [
                    .font: alpha < 0.7 ? UIFont.systemFont(ofSize: 10, weight: .semibold) : font,
                    .foregroundColor: color.withAlphaComponent(alpha * color.cgColor.alpha),
                ]))
            }
        }
        label.attributedText = text
        return label
    }

    func setSelected(_ selected: Bool, animated: Bool) {
        accessibilityTraits = selected ? [.button, .selected] : .button
        let changes = {
            self.alpha = selected ? 1 : 0.78
            // Width only, so the selected bar never looks taller than the rest.
            self.transform = selected ? .identity : CGAffineTransform(scaleX: 0.98, y: 1)
        }
        if animated, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
        } else {
            changes()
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
