import SwiftUI
import UIKit

/// The session overview card from the main app: page one is a body map of
/// this session (or this week), page two is this week's targets. Swipe or tap
/// the dots to switch. Ported from `SessionMuscleMapSection`,
/// `SessionOverviewPager` and `SessionWeeklyGoalsCard`.
final class WeeklyOverviewView: UIView, UIScrollViewDelegate {
    static let defaultMapHeight: CGFloat = 220
    /// The body map card's height; a wide layout makes it taller to fill its column.
    var mapHeight = WeeklyOverviewView.defaultMapHeight {
        didSet {
            guard abs(mapHeight - oldValue) > 0.5 else { return }
            setNeedsLayout()
            updateHeight()
        }
    }
    private static let inset: CGFloat = 20

    /// Called whenever the card's height changes (while swiping between pages).
    var onHeightChange: ((CGFloat) -> Void)?
    /// Called when a weekly target tile is tapped.
    var onSelectCategory: ((String) -> Void)?
    /// Called with an exercise id when its add button on the coach page is tapped.
    var onAddExercise: ((String) -> Void)?

    private let scroller = UIScrollView()
    private let mapCard = UIView()
    let canvas = BodyMapCanvasView()
    /// Called when a muscle on the map is tapped; true when the map shows the whole week.
    var onSelectRegion: ((Int, Bool) -> Void)?
    private let periodButton = UIButton(type: .system)
    private let goals = WeeklyGoalsView()
    private let coach = CoachSuggestionsView()
    private let dots = PageDotsButton()
    private var showsWeek = false
    /// Where the pager is, in pages: 0 is the body map, 1 the next page, and so on.
    private var position: CGFloat = 0
    private var goalsHeight: CGFloat = 220
    private var coachHeight: CGFloat = 0
    private var sessionUsage: [MuscleUsage] = []
    private var weekUsage: [MuscleUsage] = []
    private var targets: [WeeklyTarget] = []
    /// Weekly targets with live-session focused sets folded in (for body-map fill).
    private var mapTargets: [WeeklyTarget] = []
    private var hasGoals: Bool { !goals.isEmpty }
    /// Keep the page present while loading, unless AI features are disabled.
    private var hasCoach = AISettings.enabled
    /// Goals when there are any, then the body map (the default page), then the coach page when there are suggestions.
    private var pageNames: [String] {
        (hasCoach ? ["workout suggestions"] : []) + ["body map"] + (hasGoals ? ["weekly goals"] : [])
    }
    private var pageCount: Int { pageNames.count }
    private var mapPage: Int { hasCoach ? 1 : 0 }
    /// The pager opens on the body map; it's placed once, so later updates keep the reader's place.
    private var placedDefaultPage = false
    private var coachPage: Int { 0 }
    private var goalsPage: Int { hasCoach ? 2 : 1 }

    /// The card's current height, between the map and goals heights.
    private(set) var height: CGFloat = WeeklyOverviewView.defaultMapHeight

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true

        scroller.isPagingEnabled = true
        scroller.showsHorizontalScrollIndicator = false
        scroller.alwaysBounceVertical = false
        scroller.delegate = self
        scroller.contentInsetAdjustmentBehavior = .never
        addSubview(scroller)

        mapCard.backgroundColor = .secondarySystemGroupedBackground
        mapCard.layer.cornerRadius = 22
        mapCard.layer.cornerCurve = .continuous
        mapCard.clipsToBounds = true
        mapCard.addSubview(canvas)
        canvas.isAccessibilityElement = true
        canvas.accessibilityTraits = .image
        scroller.addSubview(mapCard)
        mapCard.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(mapTapped(_:))))
        canvas.setRegionActions { [weak self] id in
            guard let self else { return }
            self.onSelectRegion?(id, self.showsWeek)
        }

        configurePeriodButton()
        mapCard.addSubview(periodButton)

        goals.onSelect = { [weak self] name in self?.onSelectCategory?(name) }
        scroller.addSubview(goals)
        coach.onAdd = { [weak self] exerciseId in self?.onAddExercise?(exerciseId) }
        scroller.addSubview(coach)

        dots.addAction(UIAction { [weak self] _ in self?.togglePage() }, for: .touchUpInside)
        addSubview(dots)
        updateDots()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func update(sessionUsage: [MuscleUsage], weekUsage: [MuscleUsage], targets: [WeeklyTarget], items: [WeeklyProgress.Item], suggestions: CoachSuggestions? = nil) {
        if hasCoach != AISettings.enabled {
            hasCoach = AISettings.enabled
            placedDefaultPage = false
        }
        coach.isHidden = !hasCoach
        self.sessionUsage = sessionUsage
        self.weekUsage = weekUsage
        self.targets = targets
        // totalSets already includes the live session's primary-category credit.
        self.mapTargets = items.filter { !$0.isAll }.map { item in
            var target = item.target
            target.currentSets = item.totalSets
            return target
        }
        goals.items = WeeklyProgress.sorted(items)
        coach.suggestions = suggestions
        dots.pageCount = pageCount
        scroller.isScrollEnabled = pageCount > 1
        dots.isHidden = pageCount <= 1
        if pageCount <= 1, position > 0 {
            scroller.setContentOffset(.zero, animated: false)
        }
        redrawMap()
        setNeedsLayout()
    }

    @objc private func mapTapped(_ recognizer: UITapGestureRecognizer) {
        guard let id = canvas.regionID(near: recognizer.location(in: canvas)) else { return }
        onSelectRegion?(id, showsWeek)
    }

    private func configurePeriodButton() {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .gray()
            configuration.cornerStyle = .capsule
        }
        configuration.imagePadding = 6
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        configuration.baseForegroundColor = .label
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
            return attributes
        }
        periodButton.configuration = configuration
        periodButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.showsWeek.toggle()
            UISelectionFeedbackGenerator().selectionChanged()
            self.redrawMap(animated: true, haptics: true)
        }, for: .touchUpInside)
        updatePeriodButton()
    }

    private func updatePeriodButton() {
        // The button names the other view, like the main app.
        periodButton.configuration?.title = showsWeek ? "This session" : "This week"
        periodButton.configuration?.image = UIImage(systemName: showsWeek ? "figure.strengthtraining.traditional" : "calendar")
        periodButton.accessibilityLabel = showsWeek ? "Show this session body map" : "Show this week's body map"
    }

    private func redrawMap(animated: Bool = false, haptics: Bool = false) {
        updatePeriodButton()
        let usage = showsWeek ? weekUsage + sessionUsage : sessionUsage
        canvas.setUsage(regions: WeeklyProgress.regions(from: usage),
                        targets: showsWeek ? mapTargets : nil,
                        animated: animated,
                        haptics: haptics)
        canvas.accessibilityLabel = "Body map for \(showsWeek ? "this week" : "this session")"
        canvas.setNeedsDisplay()
        // The pill's label changes length.
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Geometry follows the pager and table header directly, even when an
        // enclosing navigation or table update has an animation transaction.
        UIView.performWithoutAnimation { layoutPages() }
    }

    private func layoutPages() {
        let width = bounds.width
        let pageWidth = width - 2 * Self.inset
        // Resizing the pager moves its offset, so keep the page it was on.
        let oldWidth = scroller.bounds.width
        let page = position.rounded()
        goalsHeight = goals.height(forWidth: pageWidth)
        // Same height as the weekly goals page, so the card keeps one size; the list scrolls inside it.
        coachHeight = hasGoals ? goalsHeight : coach.height(forWidth: pageWidth)
        scroller.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        scroller.contentSize = CGSize(width: width * CGFloat(pageCount), height: bounds.height)
        mapCard.frame = CGRect(x: width * CGFloat(mapPage) + Self.inset, y: 0, width: pageWidth, height: mapHeight)
        canvas.frame = mapCard.bounds.insetBy(dx: 8, dy: 8)
        let buttonSize = periodButton.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 30))
        periodButton.frame = CGRect(x: 10, y: 10, width: buttonSize.width, height: 30)
        goals.frame = CGRect(x: width * CGFloat(goalsPage) + Self.inset, y: 0, width: pageWidth, height: goalsHeight)
        coach.frame = CGRect(x: width * CGFloat(coachPage) + Self.inset, y: 0, width: pageWidth, height: coachHeight)
        // 44pt touch target; the 36x24 glass sits 10pt inside the card's corner.
        // Each extra dot widens the capsule to the left, keeping its right edge fixed.
        let dotsWidth = PageDotsButton.width(for: pageCount)
        dots.frame = CGRect(x: width - Self.inset - 10 - 36 - 4 - (dotsWidth - 44), y: 0, width: dotsWidth, height: 44)
        if !placedDefaultPage, width > 0 {
            placedDefaultPage = true
            scroller.setContentOffset(CGPoint(x: width * CGFloat(mapPage), y: 0), animated: false)
            position = CGFloat(mapPage)
        } else if width > 0, oldWidth > 0, abs(width - oldWidth) > 0.5 {
            scroller.setContentOffset(CGPoint(x: width * page, y: 0), animated: false)
            position = page
        }
        updateHeight()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0 else { return }
        position = max(0, scrollView.contentOffset.x / scrollView.bounds.width)
        updateDots()
        updateHeight()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// The page heights in order, matching `pageNames`.
    private var pageHeights: [CGFloat] {
        (hasCoach ? [coachHeight] : []) + [mapHeight] + (hasGoals ? [goalsHeight] : [])
    }

    private func updateHeight() {
        let heights = pageHeights
        let target: CGFloat
        if heights.count < 2 {
            target = heights[0]
        } else if UIAccessibility.isReduceMotionEnabled {
            target = heights[min(heights.count - 1, Int(position.rounded()))]
        } else {
            // The card grows and shrinks smoothly between neighbouring pages.
            let clamped = min(max(0, position), CGFloat(heights.count - 1))
            let index = min(Int(clamped), heights.count - 2)
            let fraction = clamped - CGFloat(index)
            target = heights[index] + (heights[index + 1] - heights[index]) * fraction
        }
        guard abs(target - height) > 0.5 else { return }
        height = target
        onHeightChange?(target)
    }

    private var currentPage: Int {
        min(pageCount - 1, max(0, Int(position.rounded())))
    }

    private func updateDots() {
        let page = currentPage
        dots.page = page
        // The dots show where you are; the label says where a tap goes.
        let next = (page + 1) % pageCount
        dots.accessibilityLabel = pageNames.indices.contains(next) ? "Show \(pageNames[next])" : nil
    }

    private func togglePage() {
        let next = (currentPage + 1) % pageCount
        UISelectionFeedbackGenerator().selectionChanged()
        scroller.setContentOffset(CGPoint(x: CGFloat(next) * scroller.bounds.width, y: 0), animated: !UIAccessibility.isReduceMotionEnabled)
    }
}

/// Two dots in an interactive glass capsule; tapping switches pages.
private final class PageDotsButton: UIButton {
    var page = 0 {
        didSet { if page != oldValue { applyDots() } }
    }
    var pageCount = 2 {
        didSet { if pageCount != oldValue { applyDots(); invalidateIntrinsicContentSize() } }
    }

    /// The capsule's width for this many dots, inside its 44-point touch target.
    static func width(for count: Int) -> CGFloat {
        44 + CGFloat(max(0, count - 2)) * 11
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        var style: UIButton.Configuration
        if #available(iOS 26.0, *) {
            style = .glass()
        } else {
            style = .gray()
        }
        style.cornerStyle = .capsule
        // Keep the compact capsule inside its full 44-point touch target.
        style.background.backgroundInsets = NSDirectionalEdgeInsets(top: 10, leading: 4, bottom: 10, trailing: 4)
        configuration = style
        isAccessibilityElement = true
        accessibilityTraits = .button
        applyDots()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyDots()
    }

    private func applyDots() {
        // Native image content participates in the glass button's deformation;
        // sibling dot views remain stationary while its glass scales.
        let count = max(2, pageCount)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 17 + CGFloat(count - 2) * 11, height: 6)).image { _ in
            for index in 0..<count {
                let color = index == page ? UIColor.label : UIColor.secondaryLabel.withAlphaComponent(0.35)
                color.resolvedColor(with: traitCollection).setFill()
                UIBezierPath(ovalIn: CGRect(x: CGFloat(index) * 11, y: 0, width: 6, height: 6)).fill()
            }
        }
        configuration?.image = image.withRenderingMode(.alwaysOriginal)
    }
}

/// "This week's target" title over a two-column grid of goal tiles. The live
/// workout's overview pages to it; Home shows it under the body map.
final class WeeklyGoalsView: UIView {
    /// Called when a category tile is tapped. Leave nil for read-only tiles.
    var onSelect: ((String) -> Void)? {
        didSet {
            guard (onSelect == nil) != (oldValue == nil) else { return }
            rebuild()
        }
    }
    /// Called with the whole item when any tile, "All" included, is tapped.
    /// Takes over from `onSelect` when both are set.
    var onSelectItem: ((WeeklyProgress.Item) -> Void)? {
        didSet {
            guard (onSelectItem == nil) != (oldValue == nil) else { return }
            rebuild()
        }
    }
    var onEdit: (() -> Void)? {
        didSet { editButton.isHidden = onEdit == nil }
    }
    var items: [WeeklyProgress.Item] = [] {
        didSet {
            guard items != oldValue else { return }
            rebuild()
        }
    }

    var adaptsToHomeTextSize = false {
        didSet {
            title.font = .preferredFont(forTextStyle: .headline)
            title.adjustsFontForContentSizeCategory = adaptsToHomeTextSize
            title.numberOfLines = adaptsToHomeTextSize ? 0 : 1
            rebuild()
        }
    }

    var isEmpty: Bool { items.isEmpty }
    var headingFont: UIFont {
        get { title.font }
        set { title.font = newValue }
    }

    private let title = UILabel()
    private let editButton = UIButton(type: .system)
    private var tiles: [GoalTileView] = []
    private static let spacing: CGFloat = 6
    /// Gap between tiles in Home's grid.
    private static let homeTileGap: CGFloat = 6
    private static let titleTop: CGFloat = 14
    private static let titleHeight: CGFloat = 22
    private static let titleGap: CGFloat = 12

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.text = AppLanguage.text("This week's target")
        title.font = UIFont.rounded(18, .bold)
        title.textColor = .label
        title.accessibilityTraits = .header
        addSubview(title)
        // Same glass capsule as Home's Leaderboard and View all buttons.
        var edit = UIButton.Configuration.glassOrGray()
        edit.cornerStyle = .capsule
        edit.title = AppLanguage.text("Edit")
        edit.baseForegroundColor = .label
        edit.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        edit.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
            return attributes
        }
        editButton.configuration = edit
        editButton.accessibilityLabel = "Edit weekly target"
        editButton.addAction(UIAction { [weak self] _ in self?.onEdit?() }, for: .touchUpInside)
        editButton.isHidden = true
        addSubview(editButton)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (goals: WeeklyGoalsView, _) in
            guard goals.adaptsToHomeTextSize else { return }
            goals.editButton.setNeedsUpdateConfiguration()
            goals.invalidateIntrinsicContentSize()
            goals.setNeedsLayout()
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        if adaptsToHomeTextSize, width > 0 { return layoutHome(width: width, applyingFrames: false) }
        let rows = (items.count + 1) / 2
        guard rows > 0 else { return WeeklyOverviewView.defaultMapHeight }
        return Self.titleTop + Self.titleHeight + Self.titleGap
            + CGFloat(rows) * GoalTileView.height + CGFloat(rows - 1) * Self.spacing
    }

    private func rebuild() {
        tiles.forEach { $0.removeFromSuperview() }
        let selectsAll = onSelectItem != nil
        let selectable = onSelect != nil || selectsAll
        tiles = items.map { item in
            let tile = GoalTileView(item: item, selectable: selectable, selectsAll: selectsAll, reflowsText: adaptsToHomeTextSize)
            tile.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                if let onSelectItem = self.onSelectItem { onSelectItem(item) } else { self.onSelect?(item.name) }
            }, for: .touchUpInside)
            addSubview(tile)
            return tile
        }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    /// Lets a stack view size it; the frame-laid-out overview ignores this.
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: height(forWidth: bounds.width))
    }

    private var measuredWidth: CGFloat = 0

    private func layoutHome(width: CGFloat, applyingFrames: Bool) -> CGFloat {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let gap = HomeSpacing.itemGap
        let editSize = editButton.isHidden ? .zero : editButton.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let titleWidth = max(1, stacked ? width : width - (editButton.isHidden ? 0 : editSize.width + gap))
        let titleHeight = ceil(title.sizeThatFits(CGSize(width: titleWidth, height: .greatestFiniteMagnitude)).height)
        let headerHeight = stacked ? titleHeight + (editButton.isHidden ? 0 : gap + editSize.height) : max(titleHeight, editSize.height)
        if applyingFrames {
            title.frame = CGRect(x: 0, y: stacked ? 0 : (headerHeight - titleHeight) / 2, width: titleWidth, height: titleHeight)
            editButton.frame = CGRect(x: stacked ? 0 : width - editSize.width,
                                      y: stacked ? titleHeight + gap : (headerHeight - editSize.height) / 2,
                                      width: editSize.width, height: editSize.height)
        }
        var y = headerHeight + gap
        let columns = stacked ? 1 : 2
        // Tighter than the section gap so the tiles read as one grid.
        let tileGap = Self.homeTileGap
        let tileWidth = max(1, (width - CGFloat(columns - 1) * tileGap) / CGFloat(columns))
        for index in stride(from: 0, to: tiles.count, by: columns) {
            let row = tiles[index..<min(index + columns, tiles.count)]
            let height = row.map { $0.homeHeight(width: tileWidth, traits: traitCollection) }.max() ?? 0
            if applyingFrames {
                for (column, tile) in row.enumerated() {
                    tile.frame = CGRect(x: CGFloat(column) * (tileWidth + tileGap), y: y, width: tileWidth, height: height)
                }
            }
            y += height + tileGap
        }
        return y - (tiles.isEmpty ? 0 : tileGap)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if adaptsToHomeTextSize {
            if bounds.width != measuredWidth {
                measuredWidth = bounds.width
                invalidateIntrinsicContentSize()
            }
            _ = layoutHome(width: bounds.width, applyingFrames: true)
            return
        }
        let editSize = editButton.sizeThatFits(CGSize(width: 200, height: 60))
        editButton.frame = CGRect(
            x: bounds.width - editSize.width,
            y: Self.titleTop + (Self.titleHeight - editSize.height) / 2,
            width: editSize.width,
            height: editSize.height
        )
        title.frame = CGRect(x: 0, y: Self.titleTop, width: max(0, editButton.frame.minX - 8), height: Self.titleHeight)
        let columnWidth = (bounds.width - Self.spacing) / 2
        let top = Self.titleTop + Self.titleHeight + Self.titleGap
        for (index, tile) in tiles.enumerated() {
            let row = CGFloat(index / 2)
            let column = CGFloat(index % 2)
            tile.frame = CGRect(
                x: column * (columnWidth + Self.spacing),
                y: top + row * (GoalTileView.height + Self.spacing),
                width: columnWidth,
                height: GoalTileView.height
            )
        }
    }
}

/// One category: name, when last trained, sets/goal, and a segmented bar.
final class GoalTileView: UIControl {
    static let height: CGFloat = 66

    private let name = UILabel()
    private let ago = UILabel()
    private let count = UILabel()
    private let bar = SegmentBarView()
    private let pressTint = UIView()

    private let reflowsText: Bool
    private let fullAgo: String
    private let compactAgo: String

    init(item: WeeklyProgress.Item, selectable: Bool = true, selectsAll: Bool = false, reflowsText: Bool = false) {
        self.reflowsText = reflowsText
        self.fullAgo = WeeklyProgress.lastTrainedText(item) ?? (AppLanguage.usesUkrainian ? "4+ тиж." : "4w+ ago")
        self.compactAgo = WeeklyProgress.lastTrainedText(item, compact: true) ?? (AppLanguage.usesUkrainian ? "4+ тиж." : "4w+")
        super.init(frame: .zero)
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous

        let muscleKey = "muscle." + item.name
        let muscleName = AppLanguage.text(muscleKey)
        name.text = muscleName == muscleKey ? item.name : muscleName
        name.font = UIFont.rounded(15, .semibold)
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.7
        name.textColor = .label
        // Nothing found in the weeks the server searched: say so, rather than leave a gap.
        let agoText = fullAgo
        ago.text = agoText
        ago.font = UIFont.rounded(11, .regular)
        ago.adjustsFontSizeToFitWidth = true
        ago.minimumScaleFactor = 0.75
        ago.textColor = .secondaryLabel
        let countText = NSMutableAttributedString(string: "\(item.totalSets)", attributes: [.foregroundColor: UIColor.label])
        countText.append(NSAttributedString(string: "/\(item.targetSets)", attributes: [.foregroundColor: UIColor.secondaryLabel]))
        count.attributedText = countText
        count.font = UIFont.rounded(12, .bold)
        count.textAlignment = .right
        for label in [name, ago, count] {
            label.isUserInteractionEnabled = false
            addSubview(label)
        }
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if reflowsText {
            for label in [name, ago, count] {
                label.numberOfLines = 0
                label.adjustsFontSizeToFitWidth = false
                label.textAlignment = .left
            }
        }

        bar.item = item
        bar.isUserInteractionEnabled = false
        addSubview(bar)

        // Tint only the surface on press; scaling a frame-laid-out tile can
        // distort its spacing when the overview lays out during tracking.
        pressTint.backgroundColor = UIColor.label.withAlphaComponent(0.05)
        pressTint.layer.cornerRadius = 16
        pressTint.layer.cornerCurve = .continuous
        pressTint.isUserInteractionEnabled = false
        pressTint.accessibilityElementsHidden = true
        pressTint.alpha = 0
        insertSubview(pressTint, at: 0)

        // "All" is a readable summary, rather than a disabled-looking button.
        let tappable = selectable && (selectsAll || !item.isAll)
        isEnabled = tappable
        isAccessibilityElement = true
        accessibilityTraits = tappable ? .button : .staticText
        accessibilityLabel = [item.name, "\(item.totalSets) of \(item.targetSets) sets", agoText].compactMap { $0 }.joined(separator: ", ")
        accessibilityHint = tappable ? (selectsAll ? "Shows this week's \(item.isAll ? "" : "\(item.name) ")sets" : "Shows \(item.name) exercises") : nil
    }

    required init?(coder: NSCoder) {
        nil
    }

    func homeHeight(width: CGFloat, traits: UITraitCollection) -> CGFloat {
        layoutHome(width: width, traits: traits, applyingFrames: false)
    }

    private func layoutHome(width: CGFloat, traits: UITraitCollection, applyingFrames: Bool) -> CGFloat {
        name.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .rounded(15, .semibold), compatibleWith: traits)
        ago.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .rounded(11, .regular), compatibleWith: traits)
        count.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .rounded(12, .bold), compatibleWith: traits)
        let inset: CGFloat = 12
        // The segment bar runs closer to the card edges than the text does.
        let barInset: CGFloat = 9
        let available = max(1, width - 2 * inset)
        func fit(_ label: UILabel, _ width: CGFloat) -> CGFloat {
            ceil(label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        }
        var y = inset
        // Count sits on the name's line, right-aligned, while the name keeps
        // most of the width; very narrow tiles fall back to stacking.
        let countSize = count.sizeThatFits(CGSize(width: available, height: .greatestFiniteMagnitude))
        let nameWidth = available - ceil(countSize.width) - 8
        ago.text = fullAgo
        let nameNatural = ceil(name.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).width)
        var agoNatural = ceil(ago.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).width)
        if nameNatural + 6 + agoNatural > nameWidth {
            ago.text = compactAgo
            agoNatural = ceil(ago.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).width)
        }
        if !(ago.text ?? "").isEmpty, nameNatural + 6 + agoNatural <= nameWidth {
            // "Triceps 5d ago" on one line, the count at the right edge.
            let nameHeight = fit(name, nameNatural)
            if applyingFrames {
                name.frame = CGRect(x: inset, y: y, width: nameNatural, height: nameHeight)
                let agoHeight = ceil(ago.sizeThatFits(CGSize(width: agoNatural, height: .greatestFiniteMagnitude)).height)
                let agoY = y + (name.font.ascender - ago.font.ascender)
                ago.frame = CGRect(x: inset + nameNatural + 6, y: agoY, width: agoNatural, height: agoHeight)
                ago.textAlignment = .left
                let countY = y + (name.font.ascender - count.font.ascender)
                count.frame = CGRect(x: inset + available - ceil(countSize.width), y: countY,
                                     width: ceil(countSize.width), height: ceil(countSize.height))
                count.textAlignment = .right
            }
            y += max(nameHeight, ceil(countSize.height))
            let barHeight: CGFloat = 19
            if applyingFrames { bar.frame = CGRect(x: barInset, y: y + 8, width: width - 2 * barInset, height: barHeight) }
            return y + 8 + barHeight + barInset
        }
        if nameWidth >= available * 0.45 {
            let nameHeight = fit(name, nameWidth)
            if applyingFrames {
                name.frame = CGRect(x: inset, y: y, width: nameWidth, height: nameHeight)
                // Share the name's first baseline.
                let countY = y + (name.font.ascender - count.font.ascender)
                count.frame = CGRect(x: inset + available - ceil(countSize.width), y: countY,
                                     width: ceil(countSize.width), height: ceil(countSize.height))
                count.textAlignment = .right
            }
            y += max(nameHeight, ceil(countSize.height)) + 2
        } else {
            for label in [name, count] {
                let height = fit(label, available)
                if applyingFrames {
                    label.frame = CGRect(x: inset, y: y, width: available, height: height)
                    label.textAlignment = .left
                }
                y += height + 2
            }
        }
        if !(ago.text ?? "").isEmpty {
            let height = fit(ago, available)
            if applyingFrames { ago.frame = CGRect(x: inset, y: y, width: available, height: height) }
            y += height
        }
        let barHeight: CGFloat = 19
        if applyingFrames { bar.frame = CGRect(x: barInset, y: y + 8, width: width - 2 * barInset, height: barHeight) }
        return y + 8 + barHeight + barInset
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pressTint.frame = bounds
        if reflowsText {
            _ = layoutHome(width: bounds.width, traits: traitCollection, applyingFrames: true)
            return
        }
        let inset: CGFloat = 10
        let countWidth = count.intrinsicContentSize.width
        count.frame = CGRect(x: bounds.width - inset - countWidth, y: 10, width: countWidth, height: 20)
        let available = count.frame.minX - inset - 6
        let agoWidth = ago.text == nil ? 0 : min(ago.intrinsicContentSize.width, available * 0.4)
        let nameWidth = max(0, min(name.intrinsicContentSize.width, available - agoWidth - (agoWidth > 0 ? 4 : 0)))
        name.frame = CGRect(x: inset, y: 10, width: nameWidth, height: 20)
        let agoX = name.frame.maxX + 4
        ago.frame = CGRect(x: agoX, y: 11, width: max(0, count.frame.minX - 2 - agoX), height: 18)
        bar.frame = CGRect(x: inset, y: 36, width: bounds.width - 2 * inset, height: 20)
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            UIView.animate(withDuration: isHighlighted ? 0.1 : 0.16, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                self.pressTint.alpha = self.isHighlighted && self.isEnabled ? 1 : 0
            }
        }
    }
}

/// Up to 24 segments: completed sets solid with a darker
/// leading edge, this session's sets faded, the rest gray. On iOS 26 the
/// filled segments are tinted Liquid Glass; earlier systems draw them flat.
private final class SegmentBarView: UIView {
    var item: WeeklyProgress.Item? {
        didSet {
            setNeedsDisplay()
            setNeedsLayout()
        }
    }

    private var glassPieces: [UIVisualEffectView] = []
    private var usesGlass: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        nil
    }

    private struct Layout {
        var segments: Int
        var completed: CGFloat
        var total: CGFloat
        var width: CGFloat
        var gap: CGFloat

        func frame(_ index: Int, height: CGFloat) -> CGRect {
            CGRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: height)
        }
    }

    private func layout(for item: WeeklyProgress.Item) -> Layout {
        let completed = WeeklyProgress.barProgress(target: item.targetSets, sets: item.completedSets)
        let total = WeeklyProgress.barProgress(target: item.targetSets, sets: item.totalSets)
        let segments = total.segments
        let gap = min(2, bounds.width / CGFloat(segments) * 0.25)
        let width = max(0, (bounds.width - gap * CGFloat(segments - 1)) / CGFloat(segments))
        return Layout(segments: segments, completed: completed.filled, total: total.filled, width: width, gap: gap)
    }

    /// The last three completed segments darken, like the drawn bar.
    private static func shade(index: Int, completed: Int) -> CGFloat {
        [3: 0.15, 2: 0.25, 1: 0.35][completed - index] ?? 0
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard #available(iOS 26.0, *) else { return }
        guard let item, bounds.width > 0 else {
            glassPieces.forEach { $0.isHidden = true }
            return
        }
        let layout = layout(for: item)
        while glassPieces.count < Int(ceil(layout.total)) {
            let piece = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            piece.isUserInteractionEnabled = false
            addSubview(piece)
            glassPieces.append(piece)
        }
        let base = WeeklyProgress.progressColor(item)
        for (index, piece) in glassPieces.enumerated() {
            let mixed = layout.completed > CGFloat(index) && layout.completed < min(CGFloat(index + 1), layout.total)
            piece.isHidden = CGFloat(index) >= layout.total || mixed
            guard CGFloat(index) < layout.total else { continue }
            let frame = layout.frame(index, height: bounds.height)
            piece.frame = frame
            let fraction = min(1, max(0, layout.total - CGFloat(index)))
            let mask = CALayer()
            mask.frame = CGRect(x: 0, y: 0, width: frame.width * fraction, height: frame.height)
            mask.backgroundColor = UIColor.black.cgColor
            piece.layer.mask = mask
            let shade = CGFloat(index + 1) <= layout.completed ? Self.shade(index: index, completed: Int(layout.completed)) : 0
            let alpha: CGFloat = CGFloat(index) < layout.completed ? 0.85 : 0.35
            let tint = UIColor { traits in
                let color = base.resolvedColor(with: traits)
                var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, current: CGFloat = 0
                guard color.getRed(&red, green: &green, blue: &blue, alpha: &current) else { return color.withAlphaComponent(alpha) }
                let keep = 1 - shade
                return UIColor(red: red * keep, green: green * keep, blue: blue * keep, alpha: alpha)
            }
            let effect = UIGlassEffect(style: .regular)
            effect.tintColor = tint
            piece.effect = effect
            let (left, right) = Self.radii(frame, first: index == 0, last: index == layout.segments - 1)
            piece.cornerConfiguration = .corners(
                topLeftRadius: .fixed(left), topRightRadius: .fixed(right),
                bottomLeftRadius: .fixed(left), bottomRightRadius: .fixed(right)
            )
        }
    }

    override func draw(_ rect: CGRect) {
        guard let item else { return }
        let layout = layout(for: item)
        let color = WeeklyProgress.progressColor(item).resolvedColor(with: traitCollection)
        let empty = UIColor.secondaryLabel.withAlphaComponent(0.16).resolvedColor(with: traitCollection)

        for index in 0..<layout.segments {
            let frame = layout.frame(index, height: bounds.height)
            let path = segmentPath(frame, first: index == 0, last: index == layout.segments - 1)
            empty.setFill()
            path.fill()
            let mixed = layout.completed > CGFloat(index) && layout.completed < min(CGFloat(index + 1), layout.total)
            guard !usesGlass || mixed else { continue }
            let completed = min(1, max(0, layout.completed - CGFloat(index)))
            let total = min(1, max(0, layout.total - CGFloat(index)))
            if total > 0 {
                UIGraphicsGetCurrentContext()?.saveGState()
                path.addClip()
                color.withAlphaComponent(0.42).setFill()
                UIRectFill(CGRect(x: frame.minX, y: 0, width: frame.width * total, height: frame.height))
                color.setFill()
                UIRectFill(CGRect(x: frame.minX, y: 0, width: frame.width * completed, height: frame.height))
                UIGraphicsGetCurrentContext()?.restoreGState()
            }
        }
    }

    /// Round the row ends within their segments; keep inner joins small.
    private static func radii(_ rect: CGRect, first: Bool, last: Bool) -> (left: CGFloat, right: CGFloat) {
        let limit = min(rect.height / 2, max(0.25, rect.width * 0.35), rect.width / 2)
        let outer = min(8, rect.height / 2, rect.width / 2)
        return (first ? outer : min(5, limit), last ? outer : min(5, limit))
    }

    private func segmentPath(_ rect: CGRect, first: Bool, last: Bool) -> UIBezierPath {
        let (left, right) = Self.radii(rect, first: first, last: last)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + left, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - right, y: rect.minY))
        path.addArc(withCenter: CGPoint(x: rect.maxX - right, y: rect.minY + right), radius: right, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - right))
        path.addArc(withCenter: CGPoint(x: rect.maxX - right, y: rect.maxY - right), radius: right, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + left, y: rect.maxY))
        path.addArc(withCenter: CGPoint(x: rect.minX + left, y: rect.maxY - left), radius: left, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + left))
        path.addArc(withCenter: CGPoint(x: rect.minX + left, y: rect.minY + left), radius: left, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
        path.close()
        return path
    }
}

/// Schedules restrained, staggered soft ticks aligned to the body map's
/// muscle flip animation so switching between weekly and live session views
/// feels tactile without buzzing or rattling when many regions change at once.
enum MuscleFlipHaptics {
    struct Event: Equatable {
        var id: Int
        var delay: Double
        var strength: Double
    }

    struct Tick: Equatable {
        var id: Int
        var delay: Double
        var intensity: Double
    }

    static let minimumInterval: Double = 0.055
    static let maxTicks = 6

    static func schedule(events: [Event]) -> [Tick] {
        guard !events.isEmpty else { return [] }
        let sorted = events.sorted {
            if $0.delay != $1.delay { return $0.delay < $1.delay }
            return $0.id < $1.id
        }

        // Thin out nearly simultaneous muscles so adjacent regions merge into one crisp tick.
        var spaced: [Event] = []
        for event in sorted {
            if let last = spaced.last, event.delay - last.delay < minimumInterval {
                if event.strength > last.strength {
                    spaced[spaced.count - 1].strength = event.strength
                }
                continue
            }
            spaced.append(event)
        }

        let selected: [Event]
        if spaced.count <= maxTicks {
            selected = spaced
        } else {
            // Downsample evenly across the flip wave while keeping both endpoints.
            selected = (0..<maxTicks).map { slot in
                let index = Int((Double(slot) * Double(spaced.count - 1) / Double(maxTicks - 1)).rounded())
                return spaced[index]
            }
        }

        // Soften slightly as more ticks fire so a full-body flip reads as a gentle ripple.
        let crowdScale = max(0.70, 1.0 - Double(max(0, selected.count - 1)) * 0.06)
        return selected.map { event in
            let clamped = min(max(event.strength, 0), 1)
            let intensity = (0.28 + 0.22 * clamped) * crowdScale
            return Tick(id: event.id, delay: max(0, event.delay), intensity: intensity)
        }
    }
}

/// Front and back anatomy with each region filled by its activity level.
/// Ported from the main app's `MuscleDiagramCanvasView` (male anatomy, no reveal animation).
final class BodyMapCanvasView: UIView {
    /// Optional contrast treatment for maps presented directly on a sheet.
    var inactiveColor: UIColor? { didSet { setNeedsDisplay() } }
    /// How much of the canvas the figures fill; below 1 leaves a margin.
    var fill: CGFloat = 0.86 { didSet { setNeedsDisplay() } }
    /// Room kept clear around the figures, e.g. under a title laid over the map.
    var contentInsets: UIEdgeInsets = .zero { didSet { setNeedsDisplay() } }
    var regions: [Int: WeeklyProgress.Region] = [:]
    /// Weekly targets color regions against their goal; nil uses relative activation.
    var targets: [WeeklyTarget]?
    /// A part of the anatomy (in artwork coordinates) to fill the canvas with
    /// instead of both whole figures; the rest is cropped. See `focusRect(for:)`.
    var focus: CGRect? { didSet { if focus != oldValue { finishReveal() } } }

    var gender: BodyMapGender = BodyMapPreference.current { didSet { if gender != oldValue { finishReveal() } } }
    /// False for another athlete's map, which keeps their anatomy when the viewer's setting changes.
    var followsAppAnatomy = true
    private var bodyBounds: CGRect { CGRect(x: 0, y: 0, width: gender == .female ? 604 : 533, height: 578) }
    private var musclePaths: [Int: [Path]] { gender == .female ? FemaleMuscleMapSVGRegistry.musclePaths : MuscleMapSVGRegistry.musclePaths }
    private var revealLayers: [String: CAShapeLayer] = [:]
    private var revealGeneration = 0
    private var revealBounds = CGRect.zero
    private let flipHaptic = UIImpactFeedbackGenerator(style: .soft)
    private var flipHapticTask: Task<Void, Never>?
    private static let revealTimeScale = 1.04 / 1.26 // SGym's MuscleReveal timing.
    private static let revealGroupDuration = 0.56
    private static let revealDelayCap = 0.7
    /// Fires as each muscle rebounds out of its compression trough toward the 0.58 pop peak.
    private static let flipHapticPhase = 0.48
    private static let revealDelays: [Int: Double] = [
        1: 0.26, 2: 0.07, 3: 0.19, 4: 0.12, 5: 0.14, 6: 0.22,
        7: 0.24, 8: 0.16, 9: 0.26, 10: 0.28, 11: 0.30, 12: 0.45,
        13: 0.42, 14: 0.38, 15: 0.18, 16: 0.52, 17: 0.39, 18: 0.08,
    ]

    isolated deinit {
        flipHapticTask?.cancel()
    }

    func setUsage(regions: [Int: WeeklyProgress.Region], targets: [WeeklyTarget]?, animated: Bool, haptics: Bool = false) {
        let previous = self.regions
        let previousTargets = self.targets
        self.regions = regions
        self.targets = targets
        guard animated, selectedRegion == nil, window != nil, bounds.width > 0, !UIAccessibility.isReduceMotionEnabled else {
            finishReveal()
            return
        }
        cancelFlipHaptics()
        revealGeneration += 1
        let generation = revealGeneration
        revealBounds = bounds
        let transform = currentTransform()
        let body = bodyColor
        let timeScale = Self.revealTimeScale
        let flipHapticDelayOffset = Self.flipHapticPhase * Self.revealGroupDuration * timeScale
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        var hapticEvents: [MuscleFlipHaptics.Event] = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in 1...18 {
            guard let paths = musclePaths[id], !paths.isEmpty else { continue }
            let fromLevel = mapLevel(for: id, regions: previous, targets: previousTargets)
            let toLevel = mapLevel(for: id, regions: regions, targets: targets)
            let from = fromLevel.map(WeeklyProgress.bodyMapColor(level:)) ?? body
            let to = toLevel.map(WeeklyProgress.bodyMapColor(level:)) ?? body
            if haptics, fromLevel != nil || toLevel != nil {
                let regionDelay = min(Self.revealDelayCap, Self.revealDelays[id] ?? 0) * timeScale
                hapticEvents.append(MuscleFlipHaptics.Event(
                    id: id,
                    delay: regionDelay + flipHapticDelayOffset,
                    strength: max(fromLevel ?? 0, toLevel ?? 0)
                ))
            }
            for (index, path) in paths.enumerated() {
                let key = "\(id):\(index)"
                let shape = revealLayers[key] ?? CAShapeLayer()
                let presentation = shape.presentation()
                let initialColor = presentation?.fillColor.map(UIColor.init(cgColor:)) ?? from
                let initialScale = presentation?.value(forKeyPath: "transform.scale") as? CGFloat ?? 1
                let initialOpacity = presentation?.opacity ?? 1
                shape.removeAllAnimations()
                let transformed = path.applying(transform)
                let rect = transformed.boundingRect
                shape.bounds = CGRect(origin: .zero, size: rect.size)
                shape.contentsScale = traitCollection.displayScale
                shape.position = CGPoint(x: rect.midX, y: rect.midY)
                var local = CGAffineTransform(translationX: -rect.minX, y: -rect.minY)
                shape.path = transformed.cgPath.copy(using: &local)
                shape.fillColor = to.resolvedColor(with: traitCollection).cgColor
                if revealLayers[key] == nil { layer.addSublayer(shape); revealLayers[key] = shape }
                let stagger = min(0.21, Double(paths.filter {
                    $0.boundingRect.midY < path.boundingRect.midY - 1
                        && ($0.boundingRect.midX < bodyBounds.midX) == (path.boundingRect.midX < bodyBounds.midX)
                }.count) * 0.03)
                let scale = CAKeyframeAnimation(keyPath: "transform.scale")
                scale.values = [initialScale, 0.6, 1.07, 0.984, 1]
                let opacity = CAKeyframeAnimation(keyPath: "opacity")
                opacity.values = [initialOpacity, 0.6, 0.93, 0.984, 1]
                let color = CAKeyframeAnimation(keyPath: "fillColor")
                color.values = [0.0, 0.3, 0.75, 0.94, 1.0].map { mix in
                    Self.mix(initialColor, to, fraction: mix, traits: traitCollection).cgColor
                }
                for animation in [scale, opacity, color] {
                    animation.keyTimes = [0, 0.28, 0.58, 0.78, 1]
                    animation.duration = Self.revealGroupDuration * timeScale
                }
                let group = CAAnimationGroup()
                group.animations = [scale, opacity, color]
                group.duration = Self.revealGroupDuration * timeScale
                group.beginTime = now + min(Self.revealDelayCap, (Self.revealDelays[id] ?? 0) + stagger) * timeScale
                group.fillMode = .backwards
                shape.add(group, forKey: "muscleReveal")
            }
        }
        CATransaction.commit()
        setNeedsDisplay()
        if haptics {
            scheduleFlipHaptics(hapticEvents)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.04) { [weak self] in
            guard let self, self.revealGeneration == generation else { return }
            self.finishReveal()
        }
    }

    private func cancelFlipHaptics() {
        flipHapticTask?.cancel()
        flipHapticTask = nil
    }

    private func scheduleFlipHaptics(_ events: [MuscleFlipHaptics.Event]) {
        cancelFlipHaptics()
        let ticks = MuscleFlipHaptics.schedule(events: events)
        guard !ticks.isEmpty else { return }
        flipHaptic.prepare()
        let startedAt = CACurrentMediaTime()
        flipHapticTask = Task { @MainActor [weak self] in
            for (index, tick) in ticks.enumerated() {
                let remaining = tick.delay - (CACurrentMediaTime() - startedAt)
                if remaining > 0 {
                    try? await Task.sleep(nanoseconds: UInt64((remaining * 1_000_000_000).rounded()))
                }
                guard !Task.isCancelled,
                      let self,
                      self.window != nil,
                      !UIAccessibility.isReduceMotionEnabled else { return }
                self.flipHaptic.impactOccurred(intensity: CGFloat(tick.intensity))
                if index + 1 < ticks.count {
                    self.flipHaptic.prepare()
                }
            }
        }
    }

    /// The female artwork has one chest region, so it shows the fuller of the
    /// male chest regions and upper-chest-only workouts remain visible.
    private func mapLevel(for id: Int, regions: [Int: WeeklyProgress.Region], targets: [WeeklyTarget]?) -> Double? {
        guard gender == .female, id == 1 else { return WeeklyProgress.level(for: id, regions: regions, targets: targets) }
        return [1, 2].compactMap { WeeklyProgress.level(for: $0, regions: regions, targets: targets) }.max()
    }

    private static func mix(_ from: UIColor, _ to: UIColor, fraction: Double, traits: UITraitCollection) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var tr: CGFloat = 0, tg: CGFloat = 0, tb: CGFloat = 0, ta: CGFloat = 0
        from.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
        to.resolvedColor(with: traits).getRed(&tr, green: &tg, blue: &tb, alpha: &ta)
        let t = CGFloat(fraction)
        return UIColor(red: r + (tr-r)*t, green: g + (tg-g)*t, blue: b + (tb-b)*t, alpha: a + (ta-a)*t)
    }

    private func finishReveal() {
        cancelFlipHaptics()
        revealGeneration += 1
        revealLayers.values.forEach { $0.removeFromSuperlayer() }
        revealLayers.removeAll()
        if selectedRegion != nil { updateOutline(animated: false) }
        setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !revealLayers.isEmpty, bounds != revealBounds { finishReveal() }
        if selectedRegion != nil { updateOutline(animated: false) }
    }

    private var bodyColor: UIColor {
        inactiveColor?.resolvedColor(with: traitCollection) ?? (traitCollection.userInterfaceStyle == .dark
            ? UIColor(red: 0.34, green: 0.37, blue: 0.43, alpha: 1)
            : UIColor(red: 0.933, green: 0.945, blue: 0.949, alpha: 1))
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        NotificationCenter.default.addObserver(self, selector: #selector(anatomyChanged), name: BodyMapPreference.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(activityColorChanged), name: WeeklyProgress.activityColorDidChange, object: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    @objc private func anatomyChanged() {
        guard followsAppAnatomy else { return }
        gender = BodyMapPreference.current
    }

    @objc private func activityColorChanged() { finishReveal() }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        finishReveal()
    }

    /// The busiest figure's trained regions, padded, for `focus`: the front
    /// or the back, whichever carries more activity. Regions under a third of
    /// the busiest one are left out so assisting muscles don't widen the crop.
    func focusRect(for regions: [Int: WeeklyProgress.Region]) -> CGRect? {
        let peak = regions.values.map(\.activity).max() ?? 0
        guard peak > 0 else { return nil }
        let midX = bodyBounds.midX
        var sides: [Bool: (activity: Double, rect: CGRect)] = [:]
        for (id, region) in regions where region.activity >= peak / 3 {
            // Each region counts once per figure, however many paths draw it.
            var counted: Set<Bool> = []
            for path in musclePaths[id] ?? [] {
                let rect = path.boundingRect
                let front = rect.midX < midX
                let side = sides[front] ?? (0, .null)
                sides[front] = (side.activity + (counted.insert(front).inserted ? region.activity : 0), side.rect.union(rect))
            }
        }
        guard var rect = sides.max(by: { $0.value.activity < $1.value.activity })?.value.rect, !rect.isNull else { return nil }
        // Keep some of the body around the muscles so the crop reads as a body.
        let minimum: CGFloat = 150
        rect = rect.insetBy(dx: -max(24, (minimum - rect.width) / 2), dy: -max(24, (minimum - rect.height) / 2))
        return rect
    }

    // MARK: Selection

    /// The highlighted muscle; the rest of the body fades back.
    private(set) var selectedRegion: Int?
    private var outlineLayers: [CAShapeLayer] = []

    func select(_ id: Int?, animated: Bool) {
        guard id != selectedRegion || (id != nil && outlineLayers.isEmpty) else { return }
        selectedRegion = id
        let animates = animated && window != nil && !UIAccessibility.isReduceMotionEnabled
        if !revealLayers.isEmpty { finishReveal() }
        if animates {
            UIView.transition(with: self, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState]) {
                self.layer.displayIfNeeded()
                self.setNeedsDisplay()
                self.layer.displayIfNeeded()
            }
        } else {
            setNeedsDisplay()
        }
        updateOutline(animated: animates)
        accessibilityValue = id.flatMap(WeeklyProgress.regionName).map { AppLanguage.displayName($0, category: "muscle") }
    }

    private func updateOutline(animated: Bool) {
        outlineLayers.forEach { $0.removeFromSuperlayer() }
        outlineLayers.removeAll()
        guard let selectedRegion, bounds.width > 0, let paths = musclePaths[selectedRegion] else { return }
        let transform = currentTransform()
        for path in paths {
            let shape = CAShapeLayer()
            shape.path = path.applying(transform).cgPath
            shape.fillColor = nil
            shape.strokeColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
            shape.lineWidth = 1.5
            shape.lineJoin = .round
            shape.contentsScale = contentScaleFactor
            layer.addSublayer(shape)
            outlineLayers.append(shape)
            guard animated else { continue }
            // Draws itself around the muscle.
            let stroke = CABasicAnimation(keyPath: "strokeEnd")
            stroke.fromValue = 0
            stroke.duration = 0.36
            stroke.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.duration = 0.12
            shape.add(stroke, forKey: "stroke")
            shape.add(fade, forKey: "fade")
        }
    }

    /// VoiceOver picks muscles from the actions rotor.
    func setRegionActions(_ action: @escaping (Int) -> Void) {
        accessibilityCustomActions = WeeklyProgress.allRegionIDs.compactMap { id in
            guard musclePaths[id]?.isEmpty == false, let name = WeeklyProgress.regionName(id) else { return nil }
            return UIAccessibilityCustomAction(name: AppLanguage.displayName(name, category: "muscle")) { _ in
                action(id)
                return true
            }
        }
    }

    /// The muscle at a point, or the nearest one within a fingertip.
    func regionID(near point: CGPoint, slop: CGFloat = 12) -> Int? {
        if let id = regionID(at: point) { return id }
        for radius in stride(from: CGFloat(3), through: slop, by: 3) {
            for step in 0..<12 {
                let angle = CGFloat(step) * .pi / 6
                let probe = CGPoint(x: point.x + cos(angle) * radius, y: point.y + sin(angle) * radius)
                if let id = regionID(at: probe) { return id }
            }
        }
        return nil
    }

    private func currentTransform() -> CGAffineTransform {
        let body = bodyBounds
        let area = bounds.inset(by: contentInsets)
        if let focus, focus.width > 0, focus.height > 0 {
            let scale = min(area.width / focus.width, area.height / focus.height)
            return CGAffineTransform.identity
                .translatedBy(x: area.midX - focus.midX * scale, y: area.midY - focus.midY * scale)
                .scaledBy(x: scale, y: scale)
        }
        let scale = min(area.width / 600, area.height / 600) * fill
        let offsetX = area.minX + (area.width - 600 * scale) / 2 + ((600 - body.width) / 2 - body.minX) * scale
        let offsetY = area.minY + (area.height - 600 * scale) / 2 + ((600 - body.height) / 2 - body.minY) * scale
        return CGAffineTransform.identity.translatedBy(x: offsetX, y: offsetY).scaledBy(x: scale, y: scale)
    }

    /// Resolve a tap using the same geometry used to draw the anatomy.
    func regionID(at point: CGPoint) -> Int? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let transform = currentTransform()
        guard transform.a != 0, transform.d != 0 else { return nil }
        let localPoint = point.applying(transform.inverted())
        return (1...18).reversed().first { id in
            musclePaths[id]?.contains { $0.cgPath.contains(localPoint) } == true
        }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0, bounds.height > 0 else { return }
        let transform = currentTransform()
        let bodyColor = self.bodyColor

        context.setFillColor(bodyColor.cgColor)
        for head in (gender == .female ? FemaleMuscleMapSVGRegistry.heads : MuscleMapSVGRegistry.heads) {
            context.addPath(head.applying(transform).cgPath)
            context.fillPath()
        }
        guard revealLayers.isEmpty else { return }
        for id in 1...18 {
            guard let paths = musclePaths[id] else { continue }
            let level = mapLevel(for: id, regions: regions, targets: targets)
            // An untrained muscle that's selected still reads as picked.
            let color = level.map(WeeklyProgress.bodyMapColor(level:))
                ?? (selectedRegion == id ? Theme.accent.resolvedColor(with: traitCollection).withAlphaComponent(0.45) : bodyColor)
            let faded = selectedRegion.map { $0 != id } ?? false
            context.setFillColor(faded ? color.withAlphaComponent(color.cgColor.alpha * 0.4).cgColor : color.cgColor)
            for path in paths {
                context.addPath(path.applying(transform).cgPath)
                context.fillPath()
            }
        }
    }
}

extension UIFont {
    static func rounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        UIFont.systemFont(ofSize: pointSize, weight: weight)
    }
}
