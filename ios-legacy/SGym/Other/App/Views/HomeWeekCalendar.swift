import SwiftUI

struct HomeWeekCalendar: View {
    let summary: CalendarSummary?
    let recentSessions: [RecentSession]
    let openSession: (RecentSession) -> Void
    @Binding var currentWeekStart: Date
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    private let calendar: Calendar
    private let calendarData: CalendarDerivedData
    private let preloadedWeeks: [Date: [Date]]

    private struct CalendarDerivedData {
        let sessionByDate: [String: CalendarSessionSummary]
        let recentSessionByID: [String: RecentSession]
        let restDayKeys: Set<String>

        init(summary: CalendarSummary?, recentSessions: [RecentSession], calendar: Calendar) {
            let sessions = summary?.sessions ?? []
            sessionByDate = Dictionary(uniqueKeysWithValues: sessions.map { ($0.date, $0) })
            recentSessionByID = Dictionary(uniqueKeysWithValues: recentSessions.map { ($0.id, $0) })

            let activeDates = sessionByDate.keys
                .compactMap(Self.dateKeyFormatter.date(from:))
                .sorted()
            var restDays = Set<String>()

            for (previousDate, nextDate) in zip(activeDates, activeDates.dropFirst()) {
                guard calendar.dateComponents([.day], from: previousDate, to: nextDate).day == 2,
                      let restDate = calendar.date(byAdding: .day, value: 1, to: previousDate) else {
                    continue
                }

                restDays.insert(Self.dateKeyFormatter.string(from: restDate))
            }

            restDayKeys = restDays
        }

        private static let dateKeyFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.calendar = .current
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter
        }()
    }

    init(
        summary: CalendarSummary?,
        recentSessions: [RecentSession],
        openSession: @escaping (RecentSession) -> Void,
        currentWeekStart: Binding<Date>
    ) {
        self.summary = summary
        self.recentSessions = recentSessions
        self.openSession = openSession
        self._currentWeekStart = currentWeekStart

        let calendar = Calendar.current
        self.calendar = calendar
        self.calendarData = CalendarDerivedData(
            summary: summary,
            recentSessions: recentSessions,
            calendar: calendar
        )
        self.preloadedWeeks = Self.preloadWeeks(
            around: currentWeekStart.wrappedValue,
            calendar: calendar
        )
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false
    @State private var pageWidth: CGFloat = 0
    @State private var pageOffset: CGFloat = 0
    @State private var dragAxis: Axis?
    @State private var isPaging = false
    @State private var suppressDaySelection = false
    @State private var displayedMonthTitle = ""
    @State private var titleTransitionEdge: Edge = .trailing
    /// Drives pager visuals during a settle animation while `currentWeekStart`
    /// updates immediately so the body map can transition in sync.
    @State private var pagerWeekStart: Date?

    private let daySymbols = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]

    private var visualWeekStart: Date {
        pagerWeekStart ?? currentWeekStart
    }

    private var weekDates: [Date] {
        weekDates(for: visualWeekStart)
    }

    private func monthTitle(for anchor: Date) -> String {
        if isExpanded {
            let monthDate = calendar.dateInterval(of: .month, for: anchor)?.start ?? anchor
            return Self.monthYearFormatter.string(from: monthDate)
        }

        let dates = weekDates(for: anchor)
        let first = dates.first ?? anchor
        let last = dates.last ?? anchor

        if calendar.component(.month, from: first) == calendar.component(.month, from: last) {
            return Self.monthYearFormatter.string(from: first)
        }

        return "\(Self.shortMonthFormatter.string(from: first)) - \(Self.monthYearFormatter.string(from: last))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.standard) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.content) {
                HStack(alignment: isExpanded ? .top : .center, spacing: AppTheme.Spacing.related) {
                    monthTitleLabel
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Group {
                        if #available(iOS 26, *) {
                            GlassEffectContainer(spacing: 8) {
                                headerControls
                            }
                        } else {
                            headerControls
                        }
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.screen)
                .onAppear {
                    displayedMonthTitle = monthTitle(for: visualWeekStart)
                }
                .onChange(of: currentWeekStart) { _, _ in
                    // During settle, title/body already updated at navigation start.
                    guard !isPaging else { return }
                    pagerWeekStart = nil
                    updateDisplayedMonthTitle()
                }
                .onChange(of: isExpanded) { _, _ in
                    // Expand/collapse: soft vertical replace instead of horizontal swipe.
                    titleTransitionEdge = .bottom
                    updateDisplayedMonthTitle()
                }

                VStack(spacing: AppTheme.Spacing.related) {
                    dayNameRow
                        .padding(.horizontal, AppTheme.Spacing.screen)

                    calendarPager
                }
            }
            .padding(.top, AppTheme.Spacing.content)
            .padding(.bottom, AppTheme.Spacing.related)
            .background(AppTheme.surface, in: .rect(cornerRadius: 24))
            .overlay {
                if summary == nil {
                    RoundedRectangle(cornerRadius: 24)
                        .fill(AppTheme.surface.opacity(0.72))
                        .overlay {
                            CalendarSkeletonRows()
                        }
                }
            }
            .clipShape(.rect(cornerRadius: 24))
            .contentShape(.rect(cornerRadius: 24))
            .simultaneousGesture(calendarPagingGesture)

        }
    }

    private var dayNameRow: some View {
        HStack(spacing: AppTheme.Spacing.compact) {
            ForEach(Array(daySymbols.enumerated()), id: \.offset) { index, symbol in
                Text(symbol)
                    .font(.system(size: 13, weight: isTodayIndex(index) ? .bold : .semibold, design: .rounded))
                    .foregroundStyle(isTodayIndex(index) ? .red : AppTheme.secondaryText.opacity(0.7))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 1)
    }

    private var monthTitleLabel: some View {
        VStack(alignment: .leading, spacing: 2) {
            ZStack(alignment: .leading) {
                Text(displayedMonthTitle)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .id(displayedMonthTitle)
                    .transition(monthTitleTransition)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 24, alignment: .leading)
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(displayedMonthTitle)
        }
    }

    private var monthTitleTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }

        return .asymmetric(
            insertion: .modifier(
                active: MonthTitleSlideBlurModifier(
                    x: titleInsertionX,
                    y: titleInsertionY,
                    blurred: true
                ),
                identity: MonthTitleSlideBlurModifier(x: 0, y: 0, blurred: false)
            ),
            removal: .modifier(
                active: MonthTitleSlideBlurModifier(
                    x: titleRemovalX,
                    y: titleRemovalY,
                    blurred: true
                ),
                identity: MonthTitleSlideBlurModifier(x: 0, y: 0, blurred: false)
            )
        )
    }

    private var titleInsertionX: CGFloat {
        switch titleTransitionEdge {
        case .leading: return -16
        case .trailing: return 16
        default: return 0
        }
    }

    private var titleInsertionY: CGFloat {
        titleTransitionEdge == .bottom ? 10 : 0
    }

    private var titleRemovalX: CGFloat {
        switch titleTransitionEdge {
        case .leading: return 12
        case .trailing: return -12
        default: return 0
        }
    }

    private var titleRemovalY: CGFloat {
        titleTransitionEdge == .bottom ? -8 : 0
    }

    private func prepareMonthTitleNavigation(direction: Int) {
        titleTransitionEdge = direction > 0 ? .trailing : .leading
    }

    private func nextWeekStart(direction: Int, from base: Date? = nil) -> Date {
        let origin = base ?? visualWeekStart
        if isExpanded {
            let nextMonth = Calendar.current.date(byAdding: .month, value: direction, to: origin) ?? origin
            return Calendar.current.startOfWeek(containing: nextMonth)
        }

        return Calendar.current.date(byAdding: .day, value: direction * 7, to: origin) ?? origin
    }

    private func updateDisplayedMonthTitle(for anchor: Date? = nil) {
        let nextTitle = monthTitle(for: anchor ?? visualWeekStart)
        guard nextTitle != displayedMonthTitle else { return }

        let animation: Animation? = reduceMotion
            ? nil
            : .snappy(duration: 0.22, extraBounce: 0)

        withAnimation(animation) {
            displayedMonthTitle = nextTitle
        }
    }

    private func beginWeekNavigation(direction: Int) -> Date {
        let from = visualWeekStart
        // Freeze pager on the outgoing week before publishing the destination.
        pagerWeekStart = from
        let to = nextWeekStart(direction: direction, from: from)
        prepareMonthTitleNavigation(direction: direction)
        updateDisplayedMonthTitle(for: to)
        // Publish the destination week immediately so the body map starts with us.
        currentWeekStart = to
        return from
    }

    private var headerControls: some View {
        HStack(spacing: AppTheme.Spacing.related) {
            HStack(spacing: AppTheme.Spacing.related) {
                calendarButton(systemName: "chevron.left") {
                    navigate(direction: -1)
                }

                calendarButton(systemName: "chevron.right") {
                    navigate(direction: 1)
                }
            }

            calendarButton(systemName: isExpanded ? "ellipsis.calendar" : "calendar") {
                guard !isPaging else { return }
                withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 1)) {
                    pageOffset = 0
                    isExpanded.toggle()
                }
            }
        }
    }

    private func weekRow(_ dates: [Date]) -> some View {
        HStack(spacing: AppTheme.Spacing.compact) {
            ForEach(dates, id: \.timeIntervalSinceReferenceDate) { date in
                dayCell(for: date)
            }
        }
        .padding(.horizontal, 1)
    }

    private func dayCell(for date: Date) -> some View {
        let dateKey = Self.dateKey(date)
        let daySummary = calendarData.sessionByDate[dateKey]
        let hasSession = (daySummary?.count ?? 0) > 0
        let isRestDay = !hasSession && calendarData.restDayKeys.contains(dateKey)
        let isToday = calendar.isDateInToday(date)
        let firstSession = daySummary?.sessionIds.lazy.compactMap { calendarData.recentSessionByID[$0] }.first
        let dayNumber = calendar.component(.day, from: date)
        // Compact current-week view hides the numbers under circles.
        // They remain visible in the expanded month grid and in other weeks.
        let hideDateLabel = !isExpanded && isDateInCurrentWeek(date)

        return Button {
            guard !suppressDaySelection, !isPaging else { return }
            if let firstSession {
                openSession(firstSession)
            }
        } label: {
            VStack(spacing: 3.2) {
                ZStack {
                    dayCircleBackground(hasSession: hasSession, isToday: isToday)

                    if hasSession {
                        sessionBolt(isToday: isToday)
                    } else if isRestDay {
                        restDayIcon
                    } else {
                        Text("\(dayNumber)")
                            .font(.system(size: 16, weight: isToday ? .bold : .semibold, design: .rounded))
                            .foregroundStyle(isToday ? AppTheme.primaryText : AppTheme.secondaryText)
                    }
                }

                Text("\(dayNumber)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(sessionDateTextColor(isToday: isToday))
                    .opacity((hasSession || isRestDay) && !hideDateLabel ? 1 : 0)
                    .frame(height: 12)
                    .accessibilityHidden(!hasSession && !isRestDay || hideDateLabel)
            }
            .frame(maxWidth: .infinity)
            // Keep the session date inside the row so the final week remains visible.
            // The expanded grid gets a little extra breathing room, but should keep
            // the same compact rhythm as the single-week layout.
            .frame(height: dayCellHeight)
            .contentShape(.rect)
        }
        .buttonStyle(WorkoutExercisePressButtonStyle())
        .disabled(firstSession == nil || suppressDaySelection || isPaging)
    }

    private var restDayIcon: some View {
        Image(systemName: "bed.double")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(AppTheme.secondaryText)
            .accessibilityLabel("Rest day")
    }

    private func sessionBolt(isToday: Bool) -> some View {
        Image(systemName: "bolt.fill")
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(lightningColor(isToday: isToday))
    }

    private func calendarButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(AppTheme.primaryText)
                .frame(width: 32, height: 32)
        }
        .modifier(CalendarHeaderButtonStyle())
        .buttonStyle(WorkoutExercisePressButtonStyle())
    }

    @ViewBuilder
    private func dayCircleBackground(hasSession: Bool, isToday: Bool) -> some View {
        if hasSession, !isToday, #available(iOS 26, *) {
            Color.clear
                .frame(width: 40, height: 40)
                .glassEffect(
                    .regular.tint(calendarActivityGreen.opacity(0.12)).interactive(),
                    in: Circle()
                )
        } else if isToday, #available(iOS 26, *) {
            Color.clear
                .frame(width: 40, height: 40)
                .glassEffect(
                    .regular.tint(hasSession ? highestActivityColor : AppTheme.controlSurface).interactive(),
                    in: Circle()
                )
                .shadow(color: sessionGlow(hasSession: hasSession), radius: hasSession ? 2.4 : 0)
        } else if hasSession && !isToday {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay {
                    Circle().fill(calendarActivityGreen.opacity(0.10))
                }
                .frame(width: 40, height: 40)
        } else {
            Circle()
                .fill(circleFill(hasSession: hasSession, isToday: isToday))
                .overlay {
                    Circle()
                        .stroke(circleBorder(hasSession: hasSession, isToday: isToday), lineWidth: hasSession || isToday ? 1.5 : 1)
                }
                .shadow(color: sessionGlow(hasSession: hasSession), radius: hasSession ? 2.4 : 0)
                .frame(width: 40, height: 40)
        }
    }

    private func navigate(direction: Int) {
        guard !isPaging else { return }
        guard pageWidth > 0 else {
            _ = beginWeekNavigation(direction: direction)
            pagerWeekStart = nil
            return
        }

        settlePage(direction: direction, pageWidth: pageWidth)
    }

    private var calendarPager: some View {
        GeometryReader { proxy in
            // Page width is the inset content width (card minus side gutters).
            let contentWidth = max(0, proxy.size.width - AppTheme.Spacing.screen * 2)

            // Months can have different row counts. Keep their first weeks aligned
            // so a taller adjacent month cannot shift this page down into the mask.
            HStack(alignment: .top, spacing: 0) {
                calendarPage(for: calendarAnchor(offset: -1))
                    .opacity(adjacentPageOpacity)
                    .frame(width: contentWidth, alignment: .top)

                calendarPage(for: visualWeekStart)
                    .frame(width: contentWidth, alignment: .top)

                calendarPage(for: calendarAnchor(offset: 1))
                    .opacity(adjacentPageOpacity)
                    .frame(width: contentWidth, alignment: .top)
            }
            // Keep days inset; gutters on either side are only for the edge fade.
            .padding(.horizontal, AppTheme.Spacing.screen)
            .padding(.vertical, Self.circleBleed)
            .offset(x: -contentWidth + pageOffset)
            .onAppear {
                pageWidth = contentWidth
            }
            .onChange(of: contentWidth) { _, newWidth in
                pageWidth = newWidth
            }
        }
        .frame(height: calendarPageHeight + Self.circleBleed * 2)
        .mask(calendarEdgeFadeMask)
    }

    /// Fade only in the side gutters so Sunday/Saturday circles stay fully opaque.
    private var calendarEdgeFadeMask: some View {
        HStack(spacing: 0) {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.35), location: 0.45),
                    .init(color: .black, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: AppTheme.Spacing.screen)

            Rectangle().fill(.black)

            LinearGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black.opacity(0.35), location: 0.55),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: AppTheme.Spacing.screen)
        }
    }

    private var adjacentPageOpacity: Double {
        if isPaging { return 1 }
        guard pageWidth > 0 else {
            return pageOffset != 0 || dragAxis == .horizontal ? 1 : 0
        }
        guard pageOffset != 0 || dragAxis == .horizontal else { return 0 }

        // Ease adjacent weeks in over the first ~18% of the drag.
        let progress = min(1, abs(pageOffset) / (pageWidth * 0.18))
        return Double(progress)
    }

    /// Extra space so circle shadows / glass aren’t clipped at the top/bottom.
    private static let circleBleed: CGFloat = 4

    private var dayCellHeight: CGFloat {
        isExpanded ? 64 : 56
    }

    private func calendarPage(for anchor: Date) -> some View {
        let weeks = monthWeeks(for: anchor)
        let selectedWeekIndex = weeks.firstIndex { week in
            week.contains { calendar.isDate($0, inSameDayAs: anchor) }
        } ?? 0

        // Keep the same date-identified rows alive in both layouts. Sliding the
        // month behind the viewport carries the visible week to its month position
        // on expansion and back to the top on collapse, even when interrupted.
        return VStack(spacing: 0) {
            ForEach(weeks, id: \.first) { week in
                let isSelectedWeek = week.contains { calendar.isDate($0, inSameDayAs: anchor) }
                weekRow(week)
                    .opacity(isExpanded || isSelectedWeek ? 1 : 0)
                    .allowsHitTesting(isExpanded || isSelectedWeek)
                    .accessibilityHidden(!isExpanded && !isSelectedWeek)
            }
        }
        .offset(y: isExpanded ? 0 : -CGFloat(selectedWeekIndex) * dayCellHeight)
        .frame(height: isExpanded ? CGFloat(weeks.count) * dayCellHeight : dayCellHeight, alignment: .top)
    }

    private var calendarPageHeight: CGFloat {
        guard isExpanded else { return dayCellHeight }
        let rowCount = monthWeeks(for: visualWeekStart).count
        return CGFloat(rowCount) * dayCellHeight
    }

    private func calendarAnchor(offset: Int) -> Date {
        if isExpanded {
            let date = calendar.date(byAdding: .month, value: offset, to: visualWeekStart) ?? visualWeekStart
            return calendar.startOfWeek(containing: date)
        }

        return calendar.date(byAdding: .day, value: offset * 7, to: visualWeekStart) ?? visualWeekStart
    }

    private func weekDates(for anchor: Date) -> [Date] {
        if let preloadedWeek = preloadedWeeks[anchor] {
            return preloadedWeek
        }

        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: anchor) }
    }

    private static func preloadWeeks(around anchor: Date, calendar: Calendar) -> [Date: [Date]] {
        (-2...8).reduce(into: [:]) { weeks, offset in
            guard let weekStart = calendar.date(byAdding: .day, value: offset * 7, to: anchor) else {
                return
            }

            weeks[weekStart] = (0..<7).compactMap {
                calendar.date(byAdding: .day, value: $0, to: weekStart)
            }
        }
    }

    private func monthWeeks(for anchor: Date) -> [[Date]] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: anchor) else {
            return []
        }

        let firstWeekStart = calendar.startOfWeek(containing: monthInterval.start)
        let lastOfMonth = calendar.date(byAdding: .day, value: -1, to: monthInterval.end) ?? monthInterval.start
        var weeks: [[Date]] = []
        var cursor = firstWeekStart

        while true {
            let week = weekDates(for: cursor)
            weeks.append(week)

            guard let lastDay = week.last,
                  lastDay < lastOfMonth,
                  let next = calendar.date(byAdding: .day, value: 7, to: cursor) else {
                break
            }
            cursor = next
        }

        return weeks
    }

    private func settlePage(direction: Int, pageWidth: CGFloat) {
        guard !isPaging else { return }
        isPaging = true
        _ = beginWeekNavigation(direction: direction)

        let animation: Animation? = reduceMotion
            ? nil
            : .spring(duration: 0.28, bounce: 0.06)

        withAnimation(animation, completionCriteria: .logicallyComplete) {
            pageOffset = -CGFloat(direction) * pageWidth
        } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                pagerWeekStart = nil
                pageOffset = 0
                isPaging = false
            }
        }
    }

    private var calendarPagingGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !isPaging else { return }

                if dragAxis == nil {
                    let horizontal = abs(value.translation.width)
                    let vertical = abs(value.translation.height)
                    guard max(horizontal, vertical) >= 6 else { return }
                    dragAxis = horizontal > vertical ? .horizontal : .vertical
                }

                guard dragAxis == .horizontal else { return }
                suppressDaySelection = true
                pageOffset = value.translation.width
            }
            .onEnded { value in
                defer {
                    dragAxis = nil
                    // Clear after the current touch can no longer fire a day button.
                    DispatchQueue.main.async {
                        suppressDaySelection = false
                    }
                }
                guard dragAxis == .horizontal, pageWidth > 0 else {
                    pageOffset = 0
                    return
                }

                let distance = value.translation.width
                let projectedDistance = value.predictedEndTranslation.width
                let distanceThreshold = pageWidth * 0.18
                let projectionThreshold = pageWidth * 0.35
                let shouldAdvance = abs(distance) >= distanceThreshold || abs(projectedDistance) >= projectionThreshold

                guard shouldAdvance else {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0)) {
                        pageOffset = 0
                    }
                    return
                }

                let directionSource = abs(projectedDistance) > abs(distance) ? projectedDistance : distance
                settlePage(direction: directionSource < 0 ? 1 : -1, pageWidth: pageWidth)
            }
    }

    private func isTodayIndex(_ index: Int) -> Bool {
        guard let date = calendar.date(byAdding: .day, value: index, to: visualWeekStart) else {
            return false
        }
        return calendar.isDateInToday(date)
    }

    private func isDateInCurrentWeek(_ date: Date) -> Bool {
        calendar.isDate(
            calendar.startOfWeek(containing: date),
            inSameDayAs: calendar.startOfWeek(containing: Date())
        )
    }

    private func circleFill(hasSession: Bool, isToday: Bool) -> Color {
        if hasSession && isToday {
            return highestActivityColor
        }

        if hasSession {
            return calendarActivityGreen.opacity(0.14)
        }

        if isToday {
            return AppTheme.controlSurface
        }

        return .clear
    }

    private func circleBorder(hasSession: Bool, isToday: Bool) -> Color {
        if hasSession && isToday {
            return .clear
        }
        if hasSession {
            return higherActivityColor
        }
        if isToday {
            return .clear
        }
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1, alpha: 0.34)
                : UIColor(red: 0.847, green: 0.847, blue: 0.847, alpha: 0.65)
        })
    }

    private func sessionGlow(hasSession: Bool) -> Color {
        hasSession ? highestActivityColor.opacity(0.4) : .clear
    }

    private var calendarActivityGreen: Color {
        higherActivityColor
    }

    private var higherActivityColor: Color {
        ActivityColorSettings.color(hex: higherActivityHex)
    }

    private var highestActivityColor: Color {
        ActivityColorSettings.highestColor(from: higherActivityHex)
    }

    private func lightningColor(isToday: Bool) -> Color {
        if isToday {
            return .white
        }
        return higherActivityColor
    }

    private func sessionDateTextColor(isToday: Bool) -> Color {
        guard !isToday, !ActivityColorSettings.isDefaultColor(higherActivityHex) else {
            return higherActivityColor
        }
        return ActivityColorSettings.bodyMapColor(at: 1, from: higherActivityHex)
    }

    private static func dateKey(_ date: Date) -> String {
        dateKeyFormatter.string(from: date)
    }

    private static func monthKey(_ date: Date) -> String {
        monthKeyFormatter.string(from: date)
    }
    private static let dateKeyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = .current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let monthKeyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = .current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM"
        return formatter
    }()

    private static let monthYearFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM, yyyy"
        return formatter
    }()

    private static let monthOnlyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMM")
        return formatter
    }()

    private static let shortMonthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMM")
        return formatter
    }()

    private static var accentColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.72, green: 0.82, blue: 0.98, alpha: 1)
                : UIColor(red: 0.231, green: 0.349, blue: 0.596, alpha: 1)
        })
    }
}

private struct MonthTitleSlideBlurModifier: ViewModifier {
    let x: CGFloat
    let y: CGFloat
    let blurred: Bool

    func body(content: Content) -> some View {
        content
            .opacity(blurred ? 0 : 1)
            .blur(radius: blurred ? 5 : 0)
            .offset(x: x, y: y)
    }
}
