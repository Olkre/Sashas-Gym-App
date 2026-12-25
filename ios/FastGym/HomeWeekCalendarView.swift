import UIKit

/// `home:calendarSummary`: completed workouts per local day.
struct CalendarSummary: Codable, Equatable {
    struct Day: Codable, Equatable {
        var date: String
        var count: Int
        var sessionIds: [String]
    }

    var sessions: [Day]
    var streak: Int
    var totalSessions: Int
}

/// SGym's home week calendar (`HomeWeekCalendar`): one week of day circles,
/// a bolt on workout days, a bed on single rest days between workouts. Swipe
/// sideways or use the chevrons to move between weeks; tap a workout day to
/// open that workout. The calendar button grows the card into the whole month,
/// where the chevrons and swipes move by month.
final class HomeWeekCalendarView: UIView, UIGestureRecognizerDelegate {
    /// Workout-day color: SGym's green by default, else the chosen activity color.
    static var higher: UIColor {
        WeeklyProgress.usesDefaultActivityColor
            ? UIColor(red: 0x30 / 255, green: 0xA3 / 255, blue: 0x2E / 255, alpha: 1)
            : WeeklyProgress.activityUIColor
    }
    static var highest: UIColor { WeeklyProgress.bodyMapColor(level: 1) }

    /// Called as soon as a week change starts, so the body map moves with it.
    var onWeekChange: ((Date) -> Void)?
    var onOpenSession: ((String) -> Void)?
    /// A day with several workouts: every id, and the tapped day to anchor a
    /// picker on. Without it the first workout opens.
    var onOpenSessions: (([String], UIView) -> Void)?
    /// False on another athlete's profile: workout days show, but don't open.
    var opensSessions = true {
        didSet { reloadPages() }
    }

    private(set) var weekStart: Date
    private(set) var isExpanded = false
    private var sessionsByDay: [String: [String]] = [:]
    private var restDays: Set<String> = []
    private let calendar = Calendar.current

    private static let inset: CGFloat = 20
    private static let gridInset: CGFloat = 12
    private static let compactPagerTop: CGFloat = 72

    private var largeText: Bool { traitCollection.preferredContentSizeCategory.isAccessibilityCategory }
    private var columns: Int { largeText ? 2 : 7 }
    private func titleHeight(for text: String) -> CGFloat {
        let font = titleLabel.font ?? .rounded(20, .bold)
        if !largeText { return max(28, ceil(font.lineHeight)) }
        guard bounds.width > 2 * Self.inset else { return ceil(font.lineHeight) }
        let size = (text as NSString).boundingRect(
            with: CGSize(width: bounds.width - 2 * Self.inset, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font], context: nil
        )
        return max(ceil(font.lineHeight), ceil(size.height))
    }

    private func pagerTop(for title: String) -> CGFloat {
        let height = titleHeight(for: title)
        if largeText { return 16 + height + 8 + 44 + 8 }
        return Self.compactPagerTop + (height - 28) + max(0, weekdayHeight - 18)
    }

    private var weekdayHeight: CGFloat {
        max(18, ceil(DayCell.font(13, .semibold, style: .caption1, traits: traitCollection).lineHeight))
    }
    /// Room above and below the circles so their glow isn't clipped.
    private static let bleed: CGFloat = 4

    private let titleLabel = UILabel()
    private let previousButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let expandButton = UIButton(type: .system)
    private let symbolsRow = UIStackView()
    private let pager = UIView()
    private let fade = CAGradientLayer()
    private lazy var heightConstraint = heightAnchor.constraint(equalToConstant: preferredHeight)
    /// Previous, current and next week (or month when expanded).
    private let pages = [MonthPageView(), MonthPageView(), MonthPageView()]
    private var pageOffset: CGFloat = 0
    private var paging = false
    private var expanding = false
    private lazy var pan: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
        pan.delegate = self
        return pan
    }()

    init(weekStart: Date = Date()) {
        self.weekStart = Calendar.current.fastStartOfWeek(containing: weekStart)
        super.init(frame: .zero)
        backgroundColor = Theme.surface
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        clipsToBounds = true
        NotificationCenter.default.addObserver(forName: WeeklyProgress.activityColorDidChange, object: nil, queue: .main) { [weak self] _ in
            // After the day cells have dropped their cached glass.
            DispatchQueue.main.async { self?.reloadPages() }
        }

        titleLabel.font = DayCell.font(20, .bold, style: .title2, traits: traitCollection)
        titleLabel.adjustsFontSizeToFitWidth = !largeText
        titleLabel.numberOfLines = largeText ? 0 : 1
        titleLabel.minimumScaleFactor = 0.75
        titleLabel.accessibilityTraits = .header
        addSubview(titleLabel)

        configure(previousButton, symbol: "chevron.left") { [weak self] in self?.navigate(-1) }
        configure(nextButton, symbol: "chevron.right") { [weak self] in self?.navigate(1) }
        configure(expandButton, symbol: "calendar") { [weak self] in self?.toggleExpanded() }
        [previousButton, nextButton, expandButton].forEach(addSubview)
        updateButtons()

        symbolsRow.axis = .horizontal
        symbolsRow.distribution = .fillEqually
        var displayCalendar = calendar
        displayCalendar.locale = AppLanguage.locale
        let symbols = displayCalendar.veryShortWeekdaySymbols
        for index in 0..<7 {
            let label = UILabel()
            label.text = symbols[(index + calendar.firstWeekday - 1) % 7].uppercased()
            label.textAlignment = .center
            symbolsRow.addArrangedSubview(label)
        }
        addSubview(symbolsRow)

        pages.forEach { page in
            page.onTap = { [weak self] ids, source in
                guard let self, let first = ids.first else { return }
                if ids.count > 1, let onOpenSessions = self.onOpenSessions {
                    onOpenSessions(ids, source)
                } else {
                    self.onOpenSession?(first)
                }
            }
            pager.addSubview(page)
        }
        // The pager clips vertically; the mask fades pages out in the side gutters.
        pager.clipsToBounds = true
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        pager.layer.mask = fade
        addSubview(pager)
        addGestureRecognizer(pan)
        heightConstraint.isActive = true
        reloadPages()
        updateHeader(animatedTitle: false)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (card: HomeWeekCalendarView, _) in
            card.titleLabel.font = DayCell.font(20, .bold, style: .title2, traits: card.traitCollection)
            card.titleLabel.adjustsFontSizeToFitWidth = !card.largeText
            card.titleLabel.numberOfLines = card.largeText ? 0 : 1
            card.reloadPages()
            card.heightConstraint.constant = card.preferredHeight
            card.setNeedsLayout()
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// The card's height for the shown week or month; the card owns its height constraint.
    var preferredHeight: CGFloat { height(for: weekStart) }

    /// The compact current week hides the dates under its circles, so its row
    /// only holds the circle; other weeks and the month grid keep room for them.
    private func rowHeight(for anchor: Date) -> CGFloat {
        let dayHeight = DayCell.height(traits: traitCollection)
        if largeText { return 4 * dayHeight }
        let dateHeight = isExpanded || !isCurrentWeek(anchor)
            ? ceil(DayCell.font(10, .semibold, style: .caption2, traits: traitCollection).lineHeight) + 6 : 0
        let base: CGFloat = isExpanded ? 64 : isCurrentWeek(anchor) ? 46 : 60
        return max(base, dayHeight + dateHeight)
    }

    private func height(for anchor: Date) -> CGFloat {
        pagerTop(for: title(for: anchor)) + pageHeight(for: anchor) + Self.bleed * 2 + 8
    }

    private func pageHeight(for anchor: Date) -> CGFloat {
        let rows = isExpanded ? CGFloat(monthWeeks(for: anchor).count) : 1
        return rows * rowHeight(for: anchor)
    }

    func update(summary: CalendarSummary?) {
        let days = summary?.sessions ?? []
        sessionsByDay = Dictionary(days.map { ($0.date, $0.sessionIds) }, uniquingKeysWith: { $0 + $1 })
        // A single empty day between two workouts is a rest day.
        let active = days.filter { $0.count > 0 }.compactMap { Self.dayKey.date(from: $0.date) }.sorted()
        var rest = Set<String>()
        for (previous, next) in zip(active, active.dropFirst()) {
            guard calendar.dateComponents([.day], from: previous, to: next).day == 2,
                  let day = calendar.date(byAdding: .day, value: 1, to: previous) else { continue }
            rest.insert(Self.dayKey.string(from: day))
        }
        restDays = rest
        reloadPages()
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let inset = Self.inset
        let titleHeight = titleHeight(for: titleLabel.text ?? "")
        let buttonSize: CGFloat = largeText ? 44 : 32
        let titleTop: CGFloat = largeText ? 16 : 12
        let buttonY = largeText ? titleTop + titleHeight + 8 : titleTop + (titleHeight - buttonSize) / 2
        var x = width - inset - buttonSize
        for button in [expandButton, nextButton, previousButton] {
            // Bounds and center, so a pressed (scaled) button keeps its place.
            button.bounds.size = CGSize(width: buttonSize, height: buttonSize)
            button.center = CGPoint(x: x + buttonSize / 2, y: buttonY + buttonSize / 2)
            x -= buttonSize + 8
        }
        let titleWidth = largeText ? width - 2 * inset : x + buttonSize - inset - 4
        titleLabel.bounds.size = CGSize(width: max(0, titleWidth), height: titleHeight)
        titleLabel.center = CGPoint(x: inset + titleLabel.bounds.width / 2, y: titleTop + titleHeight / 2)
        symbolsRow.isHidden = largeText
        symbolsRow.frame = CGRect(x: Self.gridInset, y: 22 + titleHeight, width: width - Self.gridInset * 2, height: weekdayHeight)
        let top = pagerTop(for: titleLabel.text ?? "")
        if !paging, !expanding, abs(heightConstraint.constant - preferredHeight) > 0.5 {
            heightConstraint.constant = preferredHeight
        }
        // The pager spans the whole card so neighbors can slide through the gutters.
        pager.frame = CGRect(x: 0, y: top, width: width, height: max(0, bounds.height - top - 8))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Taller than any month so a growing pager never shows its mask edge.
        fade.frame = CGRect(x: 0, y: 0, width: width, height: pager.bounds.height)
        let gutter = width > 0 ? Double(Self.gridInset / width) : 0
        fade.colors = [UIColor.clear, UIColor.black.withAlphaComponent(0.35), .black, .black, UIColor.black.withAlphaComponent(0.35), UIColor.clear].map(\.cgColor)
        fade.locations = [0, gutter * 0.5, gutter, 1 - gutter, 1 - gutter * 0.5, 1].map { NSNumber(value: $0) }
        CATransaction.commit()
        layoutPages()
    }

    private var pageWidth: CGFloat { max(0, bounds.width - Self.gridInset * 2) }

    private func layoutPages() {
        let width = pageWidth
        for (index, page) in pages.enumerated() {
            page.isExpanded = isExpanded
            page.columns = columns
            page.rowHeight = rowHeight(for: anchor(offset: index - 1, from: weekStart))
            // Pages stay top-aligned so a taller neighbor month can't shift this one.
            page.frame = CGRect(x: Self.gridInset + CGFloat(index - 1) * width + pageOffset, y: Self.bleed, width: width, height: page.contentHeight)
            page.setNeedsLayout()
        }
        // Neighbors ease in over the first part of a drag.
        let progress = paging ? 1 : min(1, abs(pageOffset) / max(1, width * 0.18))
        pages[0].alpha = progress
        pages[2].alpha = progress
    }

    /// Lays out the whole screen so the cards below follow the calendar's height.
    private func layoutScreen() {
        var root: UIView = self
        while let parent = root.superview { root = parent }
        root.layoutIfNeeded()
    }

    // MARK: Content

    private func anchor(offset: Int, from base: Date) -> Date {
        if isExpanded {
            guard offset != 0, let date = calendar.date(byAdding: .month, value: offset, to: base) else { return base }
            let start = calendar.fastStartOfWeek(containing: date)
            // A week that begins in the preceding month would make the pager skip the destination.
            return calendar.isDate(start, equalTo: date, toGranularity: .month)
                ? start : calendar.date(byAdding: .day, value: 7, to: start) ?? start
        }
        return calendar.date(byAdding: .day, value: offset * 7, to: base) ?? base
    }

    private func reloadPages() {
        for (index, page) in pages.enumerated() {
            let anchor = anchor(offset: index - 1, from: weekStart)
            let weeks = monthWeeks(for: anchor)
            let selected = weeks.firstIndex { calendar.isDate($0[0], inSameDayAs: anchor) } ?? 0
            page.configure(weeks: weeks, selected: selected, provider: self)
        }
        updateSymbols()
    }

    private func updateHeader(animatedTitle: Bool, direction: Int = 0) {
        setTitle(title(for: weekStart), animated: animatedTitle, direction: direction)
    }

    /// Every week touching the month that holds `anchor`, like SGym's month grid.
    private func monthWeeks(for anchor: Date) -> [[Date]] {
        guard let month = calendar.dateInterval(of: .month, for: anchor) else {
            return [week(from: anchor)]
        }
        let lastDay = calendar.date(byAdding: .day, value: -1, to: month.end) ?? month.start
        var cursor = calendar.fastStartOfWeek(containing: month.start)
        var weeks: [[Date]] = []
        while weeks.count < 6 {
            let days = week(from: cursor)
            weeks.append(days)
            guard let last = days.last, last < lastDay,
                  let next = calendar.date(byAdding: .day, value: 7, to: cursor) else { break }
            cursor = next
        }
        return weeks
    }

    private func week(from start: Date) -> [Date] {
        (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var isCurrentWeek: Bool { isCurrentWeek(weekStart) }

    private func isCurrentWeek(_ start: Date) -> Bool {
        calendar.isDate(start, inSameDayAs: calendar.fastStartOfWeek(containing: Date()))
    }

    private func updateSymbols() {
        for (index, view) in symbolsRow.arrangedSubviews.enumerated() {
            guard let label = view as? UILabel else { continue }
            let date = calendar.date(byAdding: .day, value: index, to: weekStart) ?? weekStart
            let today = calendar.isDateInToday(date)
            label.font = DayCell.font(13, today ? .bold : .semibold, style: .caption1, traits: traitCollection)
            label.textColor = today ? .systemRed : UIColor.secondaryLabel.withAlphaComponent(0.7)
        }
    }

    fileprivate func state(for date: Date) -> DayCell.State {
        let key = Self.dayKey.string(from: date)
        let ids = sessionsByDay[key] ?? []
        let currentWeek = calendar.isDate(calendar.fastStartOfWeek(containing: date), inSameDayAs: calendar.fastStartOfWeek(containing: Date()))
        return DayCell.State(
            day: calendar.component(.day, from: date),
            sessionIds: ids,
            isRest: ids.isEmpty && restDays.contains(key),
            isToday: calendar.isDateInToday(date),
            opens: opensSessions,
            // The compact current week hides the small date under its circles, like SGym;
            // the month grid always shows it.
            showsDate: isExpanded || !currentWeek
        )
    }

    private func setTitle(_ text: String, animated: Bool, direction: Int) {
        guard titleLabel.text != text else { return }
        guard animated, !UIAccessibility.isReduceMotionEnabled, window != nil else {
            titleLabel.text = text
            return
        }
        let dx: CGFloat = direction > 0 ? 16 : (direction < 0 ? -16 : 0)
        let snapshot = titleLabel.snapshotView(afterScreenUpdates: false)
        if let snapshot {
            snapshot.frame = titleLabel.frame
            addSubview(snapshot)
        }
        titleLabel.text = text
        titleLabel.alpha = 0
        titleLabel.transform = CGAffineTransform(translationX: dx, y: direction == 0 ? 10 : 0)
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.titleLabel.alpha = 1
            self.titleLabel.transform = .identity
            snapshot?.alpha = 0
            snapshot?.transform = CGAffineTransform(translationX: -dx * 0.75, y: direction == 0 ? -8 : 0)
        } completion: { _ in
            snapshot?.removeFromSuperview()
        }
    }

    // MARK: Expand

    private func toggleExpanded() {
        guard !paging, !expanding else { return }
        isExpanded.toggle()
        pageOffset = 0
        updateButtons()
        // The title swaps vertically on expand and collapse, like SGym.
        updateHeader(animatedTitle: true)
        let changes = {
            self.reloadPages()
            self.heightConstraint.constant = self.preferredHeight
            self.setNeedsLayout()
            self.layoutScreen()
        }
        guard !UIAccessibility.isReduceMotionEnabled, window != nil else {
            changes()
            return
        }
        // SGym: .spring(response: 0.36, dampingFraction: 1). Rows keep their identity,
        // so the shown week slides to its place in the month and back.
        expanding = true
        let animator = UIViewPropertyAnimator(duration: 0.36, dampingRatio: 1, animations: changes)
        animator.addCompletion { _ in self.expanding = false }
        animator.startAnimation()
    }

    private func updateButtons() {
        let unit = isExpanded ? "month" : "week"
        previousButton.accessibilityLabel = "Previous \(unit)"
        nextButton.accessibilityLabel = "Next \(unit)"
        expandButton.accessibilityLabel = isExpanded ? "Show week" : "Show month"
        let symbol = isExpanded ? "ellipsis.calendar" : "calendar"
        guard expandButton.configuration?.image != UIImage(systemName: symbol) else { return }
        let swap: () -> Void = { self.expandButton.configuration?.image = UIImage(systemName: symbol) }
        if window == nil || UIAccessibility.isReduceMotionEnabled {
            swap()
        } else {
            UIView.transition(with: expandButton, duration: 0.2, options: [.transitionCrossDissolve, .beginFromCurrentState], animations: swap)
        }
    }

    // MARK: Navigation

    private func navigate(_ direction: Int) {
        guard !paging, !expanding else { return }
        settle(direction: direction)
    }

    func jumpToCurrentWeek() {
        guard !paging, !expanding, !isCurrentWeek else { return }
        let target = calendar.fastStartOfWeek(containing: Date())
        let direction = target > weekStart ? 1 : -1
        if !isExpanded, calendar.dateComponents([.day], from: weekStart, to: target).day.map({ abs($0) / 7 }) == 1 {
            settle(direction: direction)
            return
        }
        weekStart = target
        UISelectionFeedbackGenerator().selectionChanged()
        onWeekChange?(weekStart)
        updateHeader(animatedTitle: true, direction: isExpanded ? direction : 0)
        let changes = {
            self.reloadPages()
            self.heightConstraint.constant = self.preferredHeight
            self.setNeedsLayout()
            self.layoutScreen()
        }
        guard !UIAccessibility.isReduceMotionEnabled, window != nil else {
            changes()
            return
        }
        UIViewPropertyAnimator(duration: 0.28, dampingRatio: 1, animations: changes).startAnimation()
    }

    private func settle(direction: Int) {
        guard pageWidth > 0 else { return }
        paging = true
        let destination = anchor(offset: direction, from: weekStart)
        setTitle(title(for: destination), animated: true, direction: direction)
        // Publish the new week right away so the body map and list move with the pager.
        onWeekChange?(destination)
        UISelectionFeedbackGenerator().selectionChanged()
        let finish = {
            self.weekStart = destination
            self.pageOffset = 0
            self.paging = false
            self.reloadPages()
            self.layoutPages()
        }
        let slide = {
            self.pageOffset = -CGFloat(direction) * self.pageWidth
            // Months with a different number of weeks resize the card as they slide in.
            self.heightConstraint.constant = self.height(for: destination)
            self.setNeedsLayout()
            self.layoutScreen()
        }
        guard !UIAccessibility.isReduceMotionEnabled else {
            slide()
            finish()
            return
        }
        let animator = UIViewPropertyAnimator(duration: 0.28, dampingRatio: 0.92, animations: slide)
        animator.addCompletion { _ in finish() }
        animator.startAnimation()
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard !paging, !expanding else { return }
        let width = pageWidth
        switch pan.state {
        case .changed:
            pageOffset = pan.translation(in: self).x
            layoutPages()
        case .ended, .cancelled, .failed:
            let distance = pan.translation(in: self).x
            let projected = distance + pan.velocity(in: self).x * 0.25
            let advance = pan.state == .ended && width > 0 && (abs(distance) >= width * 0.18 || abs(projected) >= width * 0.35)
            if advance {
                let source = abs(projected) > abs(distance) ? projected : distance
                settle(direction: source < 0 ? 1 : -1)
            } else {
                UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.22, delay: 0, options: [.curveEaseOut]) {
                    self.pageOffset = 0
                    self.layoutPages()
                }
            }
        default:
            break
        }
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let velocity = pan.velocity(in: self)
        // Vertical drags belong to the home scroll view.
        return abs(velocity.x) > abs(velocity.y)
    }

    // MARK: Helpers

    private func configure(_ button: UIButton, symbol: String, action: @escaping () -> Void) {
        // Plain icon buttons with no background that shrink while pressed.
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        configuration.baseForegroundColor = .label
        configuration.contentInsets = .zero
        button.configuration = configuration
        button.configurationUpdateHandler = { button in
            // No highlight fill or dimming; the scale is the feedback.
            button.configuration?.background.backgroundColor = .clear
            button.configuration?.imageColorTransformer = nil
        }
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        let press = { (pressed: Bool) in
            UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                button.transform = pressed ? CGAffineTransform(scaleX: 0.88, y: 0.88) : .identity
            }
        }
        button.addAction(UIAction { _ in press(true) }, for: [.touchDown, .touchDragEnter])
        button.addAction(UIAction { _ in press(false) }, for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
    }

    private func title(for anchor: Date) -> String {
        guard isExpanded else { return Self.title(for: anchor, calendar: calendar) }
        return Self.monthTitle(calendar.dateInterval(of: .month, for: anchor)?.start ?? anchor, calendar: calendar)
    }

    static func title(for weekStart: Date, calendar: Calendar) -> String {
        let last = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        if calendar.component(.month, from: weekStart) == calendar.component(.month, from: last) {
            return monthTitle(weekStart, calendar: calendar)
        }
        // A week spanning New Year keeps the year so the jump is clear.
        let thisYear = calendar.component(.year, from: Date())
        let sameYear = calendar.component(.year, from: weekStart) == thisYear && calendar.component(.year, from: last) == thisYear
        return "\(displayMonth(shortMonth.string(from: weekStart))) - \(displayMonth((sameYear ? monthOnly : monthYear).string(from: last)))"
    }

    /// "November" for months in the current year, "November, 2025" otherwise.
    private static func monthTitle(_ date: Date, calendar: Calendar) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
        return displayMonth((sameYear ? monthOnly : monthYear).string(from: date))
    }

    private static func displayMonth(_ text: String) -> String {
        guard AppLanguage.usesUkrainian, let first = text.first else { return text }
        return String(first).uppercased(with: AppLanguage.locale) + text.dropFirst()
    }

    private static var monthOnly: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = "LLLL"
        return formatter
    }

    static let dayKey: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static var monthYear: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = "LLLL, yyyy"
        return formatter
    }

    private static var shortMonth: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.setLocalizedDateFormatFromTemplate("MMM")
        return formatter
    }
}

/// All weeks of one month. Collapsed, the selected week sits at the top and the
/// others are hidden; expanded, every week shows in its place.
private final class MonthPageView: UIView {
    var onTap: (([String], UIView) -> Void)?
    var isExpanded = false
    var rowHeight: CGFloat = 56
    var columns = 7
    private let rows = (0..<6).map { _ in WeekRowView() }
    private var weekCount = 1
    private var selected = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        rows.forEach { row in
            row.onTap = { [weak self] ids, source in self?.onTap?(ids, source) }
            addSubview(row)
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    var contentHeight: CGFloat { isExpanded ? CGFloat(weekCount) * rowHeight : rowHeight }

    func configure(weeks: [[Date]], selected: Int, provider: HomeWeekCalendarView) {
        weekCount = max(1, weeks.count)
        self.selected = selected
        for (index, row) in rows.enumerated() {
            row.isHidden = index >= weeks.count
            if index < weeks.count {
                row.configure(days: weeks[index], provider: provider)
            }
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let shift = isExpanded ? 0 : -CGFloat(selected) * rowHeight
        for (index, row) in rows.enumerated() {
            row.columns = columns
            row.frame = CGRect(x: 0, y: CGFloat(index) * rowHeight + shift, width: bounds.width, height: rowHeight)
            row.setNeedsLayout()
            let visible = isExpanded || index == selected
            row.alpha = visible ? 1 : 0
            row.isUserInteractionEnabled = visible
            row.accessibilityElementsHidden = !visible
        }
    }
}

/// One week of day circles.
private final class WeekRowView: UIView {
    var onTap: (([String], UIView) -> Void)?
    var columns = 7
    private let cells = (0..<7).map { _ in DayCell() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        cells.forEach { cell in
            cell.addAction(UIAction { [weak self, weak cell] _ in
                guard let cell, !cell.sessionIds.isEmpty else { return }
                self?.onTap?(cell.sessionIds, cell)
            }, for: .touchUpInside)
            addSubview(cell)
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    func configure(days: [Date], provider: HomeWeekCalendarView) {
        for (cell, date) in zip(cells, days) {
            cell.apply(provider.state(for: date), date: date, traits: provider.traitCollection)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width / CGFloat(columns)
        let rowCount = (cells.count + columns - 1) / columns
        let height = bounds.height / CGFloat(rowCount)
        for (index, cell) in cells.enumerated() {
            cell.frame = CGRect(x: CGFloat(index % columns) * width, y: CGFloat(index / columns) * height,
                                width: width, height: height)
        }
    }
}

/// A 40pt day circle with the day number, a bolt or a bed, and the small date below.
fileprivate final class DayCell: UIControl {
    struct State: Equatable {
        var day: Int
        /// That day's workouts; two or more show a doubled bolt.
        var sessionIds: [String] = []
        var sessionId: String? { sessionIds.first }
        var sessionCount: Int { sessionIds.count }
        var isRest: Bool
        var isToday: Bool
        var opens = true
        var showsDate: Bool
    }

    private(set) var sessionIds: [String] = []
    private let circle = UIView()
    /// Liquid Glass behind workout days and today (iOS 26+).
    private let glass = UIVisualEffectView()
    private enum GlassStyle { case today, workout, todayWorkout }
    private var glassStyle: GlassStyle?
    private let number = UILabel()
    private let icon = UIImageView()
    /// The second, offset bolt behind `icon` on days with several workouts.
    private let backIcon = UIImageView()
    private var isDouble = false
    private let date = UILabel()
    private var largeText = false

    static func font(_ size: CGFloat, _ weight: UIFont.Weight, style: UIFont.TextStyle, traits: UITraitCollection) -> UIFont {
        UIFontMetrics(forTextStyle: style).scaledFont(for: .rounded(size, weight), compatibleWith: traits)
    }

    static func height(traits: UITraitCollection) -> CGFloat {
        if traits.preferredContentSizeCategory.isAccessibilityCategory {
            return ceil(font(16, .semibold, style: .body, traits: traits).lineHeight)
                + ceil(font(13, .semibold, style: .caption1, traits: traits).lineHeight) + 20
        }
        return max(46, ceil(font(16, .semibold, style: .body, traits: traits).lineHeight) + 10)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        circle.accessibilityIdentifier = "calendar.dayCircle"
        circle.isUserInteractionEnabled = false
        circle.layer.cornerRadius = Self.size / 2
        circle.layer.shadowOffset = .zero
        circle.layer.shadowRadius = 2.4
        addSubview(circle)
        glass.accessibilityIdentifier = "calendar.dayGlass"
        glass.isUserInteractionEnabled = false
        glass.layer.cornerRadius = Self.size / 2
        glass.clipsToBounds = true
        glass.isHidden = true
        circle.addSubview(glass)
        number.accessibilityIdentifier = "calendar.dayNumber"
        number.textAlignment = .center
        circle.addSubview(number)
        backIcon.contentMode = .center
        backIcon.isHidden = true
        circle.addSubview(backIcon)
        icon.contentMode = .center
        circle.addSubview(icon)
        date.accessibilityIdentifier = "calendar.dayDate"
        date.font = .rounded(10, .semibold)
        date.textAlignment = .center
        date.textColor = HomeWeekCalendarView.higher
        addSubview(date)
        isAccessibilityElement = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: DayCell, _: UITraitCollection) in
            cell.refreshBorder()
        }
        // A new activity color needs fresh glass; the calendar then re-applies every day.
        NotificationCenter.default.addObserver(forName: WeeklyProgress.activityColorDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.glassStyle = nil }
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    func apply(_ state: State, date day: Date, traits: UITraitCollection) {
        largeText = traits.preferredContentSizeCategory.isAccessibilityCategory
        date.font = Self.font(largeText ? 13 : 10, .semibold, style: largeText ? .caption1 : .caption2, traits: traits)
        sessionIds = state.sessionIds
        let hasSession = state.sessionId != nil
        let higher = HomeWeekCalendarView.higher
        let highest = HomeWeekCalendarView.highest
        number.text = "\(state.day)"
        number.font = Self.font(16, state.isToday ? .bold : .semibold, style: .body, traits: traits)
        number.textColor = state.isToday ? .label : .secondaryLabel
        number.isHidden = !largeText && (hasSession || state.isRest)
        icon.isHidden = !(hasSession || state.isRest)
        isDouble = hasSession && state.sessionCount > 1
        backIcon.isHidden = !isDouble
        if hasSession {
            let bolt = UIImage(systemName: "bolt.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: isDouble ? 16 : 18, weight: .bold))
            icon.image = bolt
            icon.tintColor = state.isToday ? .white : higher
            backIcon.image = bolt
            backIcon.tintColor = (state.isToday ? UIColor.white : higher).withAlphaComponent(0.45)
        } else if state.isRest {
            icon.image = UIImage(systemName: "bed.double", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
            icon.tintColor = .secondaryLabel
        }
        switch (hasSession, state.isToday) {
        case (true, true):
            circle.backgroundColor = highest
            circle.layer.borderWidth = 0
        case (true, false):
            circle.backgroundColor = higher.withAlphaComponent(0.14)
            circle.layer.borderWidth = 1.5
            circle.layer.borderColor = higher.cgColor
        case (false, true):
            circle.backgroundColor = Theme.controlSurface
            circle.layer.borderWidth = 0
        case (false, false):
            circle.backgroundColor = .clear
            circle.layer.borderWidth = 1
            circle.layer.borderColor = Self.idleBorder.resolvedColor(with: traitCollection).cgColor
        }
        circle.layer.shadowColor = highest.cgColor
        circle.layer.shadowOpacity = hasSession ? 0.4 : 0
        applyGlass(hasSession: hasSession, isToday: state.isToday)
        date.text = largeText ? day.formatted(.dateTime.weekday(.abbreviated).locale(AppLanguage.locale)) : "\(state.day)"
        // Alpha rather than isHidden so the date fades in with the month grid.
        date.alpha = largeText || ((hasSession || state.isRest) && state.showsDate) ? 1 : 0
        date.textColor = largeText ? .secondaryLabel : state.isToday ? higher : WeeklyProgress.bodyMapColor(level: 0.8)
        if largeText && state.isToday && hasSession {
            number.textColor = .white
            date.textColor = .white
        }
        isEnabled = hasSession && state.opens
        accessibilityLabel = Self.accessibilityDate.string(from: day) + (isDouble ? ", \(state.sessionCount) workouts" : hasSession ? ", workout" : state.isRest ? ", rest day" : "")
        accessibilityTraits = hasSession && state.opens ? .button : .staticText
        setNeedsLayout()
    }

    /// Workout days get green-tinted glass (stronger for today's workout);
    /// today without a workout gets clear glass. Other days stay outlined.
    private func applyGlass(hasSession: Bool, isToday: Bool) {
        guard #available(iOS 26.0, *), hasSession || isToday else {
            glass.isHidden = true
            if glassStyle != nil { glass.effect = nil }
            glassStyle = nil
            return
        }
        let style: GlassStyle = hasSession ? (isToday ? .todayWorkout : .workout) : .today
        if glassStyle != style {
            let effect = UIGlassEffect()
            if hasSession {
                effect.tintColor = isToday
                    ? HomeWeekCalendarView.highest.withAlphaComponent(0.85)
                    : Self.lightWorkoutTint
            }
            glass.effect = effect
            glassStyle = style
        }
        glass.isHidden = false
        circle.backgroundColor = .clear
        circle.layer.borderWidth = 0
        circle.layer.shadowOpacity = 0
    }

    private func refreshBorder() {
        if circle.layer.borderWidth == 1 {
            circle.layer.borderColor = Self.idleBorder.resolvedColor(with: traitCollection).cgColor
        }
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.circle.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if largeText {
            let tile = bounds.insetBy(dx: 3, dy: 3)
            circle.frame = tile
            circle.layer.cornerRadius = 16
            glass.layer.cornerRadius = 16
            glass.frame = circle.bounds
            let dateHeight = ceil(date.font.lineHeight)
            date.frame = CGRect(x: tile.minX, y: tile.minY + 6, width: tile.width, height: dateHeight)
            let symbolWidth: CGFloat = icon.isHidden ? 0 : 28
            let digitWidth = ceil(number.intrinsicContentSize.width)
            let x = max(0, (tile.width - digitWidth - symbolWidth) / 2)
            let y = dateHeight + 6
            let height = max(0, tile.height - y)
            number.frame = CGRect(x: x, y: y, width: digitWidth, height: height)
            icon.frame = CGRect(x: x + digitWidth + 4, y: y, width: symbolWidth, height: height)
            backIcon.frame = icon.frame.offsetBy(dx: -4, dy: -3)
            return
        }
        // Both week and month rows reserve the complete circle/date block.
        let scaledDiameter = max(Self.size, ceil(number.font.lineHeight) + 4)
        let diameter = min(scaledDiameter, max(0, bounds.width - 4))
        let dateHeight = ceil(date.font.lineHeight) + 2
        let blockHeight = diameter + 4 + dateHeight
        let top = max(0, (bounds.height - blockHeight) / 2)
        circle.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        circle.center = CGPoint(x: bounds.midX, y: top + diameter / 2)
        circle.layer.cornerRadius = diameter / 2
        glass.layer.cornerRadius = diameter / 2
        glass.frame = circle.bounds
        // UILabel centers the whole line box, which leaves digits ~2pt low.
        // Shift it so the digits' cap height sits on the circle's center.
        let font = number.font ?? .rounded(16, .semibold)
        let digitOffset = (font.ascender - font.capHeight / 2) - font.lineHeight / 2
        let scale = max(1, traitCollection.displayScale)
        number.frame = circle.bounds.offsetBy(dx: 0, dy: -(digitOffset * scale).rounded() / scale)
        // Two workouts: the bolts overlap, the front one down-right of center.
        let shift: CGFloat = isDouble ? 3 : 0
        icon.frame = circle.bounds.offsetBy(dx: shift, dy: shift * 0.6)
        backIcon.frame = circle.bounds.offsetBy(dx: -shift, dy: -shift * 0.6)
        date.frame = CGRect(x: 0, y: top + diameter + 4, width: bounds.width, height: dateHeight)
    }

    private static let size: CGFloat = 40

    /// Light, fresh green for past workout days' glass.
    private static let lightWorkoutTint = UIColor { traits in
        if !WeeklyProgress.usesDefaultActivityColor {
            return WeeklyProgress.activityUIColor.withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.30 : 0.22)
        }
        return traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.36, green: 0.78, blue: 0.34, alpha: 0.30)
            : UIColor(red: 0.62, green: 0.92, blue: 0.55, alpha: 0.45)
    }

    private static let idleBorder = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.34)
            : UIColor(red: 0.847, green: 0.847, blue: 0.847, alpha: 0.65)
    }

    private static let accessibilityDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        return formatter
    }()
}

extension Calendar {
    /// The first day of the week holding `date`, honoring the locale's first weekday.
    func fastStartOfWeek(containing date: Date) -> Date {
        let day = startOfDay(for: date)
        let weekday = component(.weekday, from: day)
        let offset = (weekday - firstWeekday + 7) % 7
        return self.date(byAdding: .day, value: -offset, to: day) ?? day
    }
}
