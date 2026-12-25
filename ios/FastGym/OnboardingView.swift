import UIKit
import UIKit.UIGestureRecognizerSubclass

/// First-run welcome: swipeable feature slides above a "Continue via" row of
/// sign-in options. The auth screen owns the buttons and their actions.
@MainActor
final class OnboardingView: UIView, UIScrollViewDelegate {
    private struct Slide {
        let title: String
        let body: String
        let art: UIView
        var demo: SlideDemo?
        /// True puts the slide on a surface card; by default elements sit on the page.
        var showsCard = false
    }

    private let scroll = UIScrollView()
    private let content = UIView()
    private let pager = UIScrollView()
    private var pagerHeight: NSLayoutConstraint!
    private var fitsViewport: NSLayoutConstraint!
    private var providerRow: UIStackView!
    private var footerRow: UIStackView!
    private var footerDots: [UILabel] = []
    private let pages = UIStackView()
    private let pageControl = SlideProgressIndicator()
    private var slides: [Slide] = []
    /// Slide pages by slide index.
    private var pageViews: [SlidePage] = []
    /// The slide index at each position in the pager. The current slide is
    /// kept in the middle so swiping wraps around forever in both directions.
    private var order: [Int] = []
    private var laidOutWidth: CGFloat = 0
    private var shownPage: Int?
    /// The slide whose text has been brought in. Text only starts once a slide
    /// settles, so a swipe never shows it halfway and then hides it again.
    private var textPage: Int?
    private var jumping = false
    private var autoAdvancing = false
    private var userTookOver = false
    /// The slide a swipe started from, so a settled swipe can tick once.
    private var dragStartPage: Int?

    init(providers: [UIButton], footer: [UIButton], localWorkout: UIButton? = nil) {
        super.init(frame: .zero)
        backgroundColor = Theme.pageBackground
        slides = Self.makeSlides()
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        scroll.addSubview(content)
        fitsViewport = content.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])

        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.alwaysBounceVertical = false
        pager.delegate = self
        // Any touch on a slide (e.g. scrubbing the set rulers) hands control
        // to the person, so the slides stop moving on by themselves.
        pager.addGestureRecognizer(TouchDownRecognizer { [weak self] in
            self?.userTookOver = true
            self?.stopAutoAdvance()
        })
        pager.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(pager)
        pagerHeight = pager.heightAnchor.constraint(equalToConstant: 0)
        pages.axis = .horizontal
        pages.translatesAutoresizingMaskIntoConstraints = false
        pager.addSubview(pages)
        NSLayoutConstraint.activate([
            pages.topAnchor.constraint(equalTo: pager.contentLayoutGuide.topAnchor),
            pages.bottomAnchor.constraint(equalTo: pager.contentLayoutGuide.bottomAnchor),
            pages.leadingAnchor.constraint(equalTo: pager.contentLayoutGuide.leadingAnchor),
            pages.trailingAnchor.constraint(equalTo: pager.contentLayoutGuide.trailingAnchor),
            pages.heightAnchor.constraint(equalTo: pager.frameLayoutGuide.heightAnchor),
        ])
        for (index, slide) in slides.enumerated() {
            let page = Self.page(for: slide, index: index, count: slides.count)
            page.resetDemo()
            pages.addArrangedSubview(page)
            page.widthAnchor.constraint(equalTo: pager.frameLayoutGuide.widthAnchor).isActive = true
            pageViews.append(page)
        }
        order = Array(slides.indices)
        // Dragging over the icon mosaic plays with it; stop advancing then.
        for mosaic in pageViews.flatMap({ Self.mosaics(in: $0) }) {
            mosaic.onInteract = { [weak self] in
                self?.userTookOver = true
                self?.stopAutoAdvance()
            }
        }

        pageControl.numberOfPages = slides.count
        pageControl.translatesAutoresizingMaskIntoConstraints = false
        pageControl.onSelect = { [weak self] page in
            guard let self else { return }
            self.userTookOver = true
            self.stopAutoAdvance()
            UISelectionFeedbackGenerator().selectionChanged()
            self.scroll(to: page, animated: true)
        }
        content.addSubview(pageControl)

        let divider = UIView()
        divider.backgroundColor = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.hairlineHeight().isActive = true

        let row = UIStackView(arrangedSubviews: providers)
        providerRow = row
        row.axis = .vertical
        row.distribution = .fillEqually
        row.spacing = 8

        var footerItems: [UIView] = []
        for (index, button) in footer.enumerated() {
            if var config = button.configuration {
                config.contentInsets.leading = 4
                config.contentInsets.trailing = 4
                button.configuration = config
            }
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.configuration?.titleLineBreakMode = .byTruncatingTail
            if index > 0 {
                let dot = UILabel()
                dot.text = "·"
                dot.font = .preferredFont(forTextStyle: .footnote)
                dot.adjustsFontForContentSizeCategory = true
                dot.textColor = .tertiaryLabel
                dot.isAccessibilityElement = false
                dot.setContentHuggingPriority(.required, for: .horizontal)
                dot.setContentHuggingPriority(.required, for: .vertical)
                footerItems.append(dot)
                footerDots.append(dot)
            }
            footerItems.append(button)
        }
        let footerRow = UIStackView(arrangedSubviews: footerItems)
        self.footerRow = footerRow
        footerRow.axis = .horizontal
        footerRow.distribution = .fill
        footerRow.alignment = .center
        footerRow.spacing = 2
        footerRow.translatesAutoresizingMaskIntoConstraints = false
        let footerContainer = UIView()
        footerContainer.addSubview(footerRow)
        NSLayoutConstraint.activate([
            footerRow.centerXAnchor.constraint(equalTo: footerContainer.centerXAnchor),
            footerRow.topAnchor.constraint(equalTo: footerContainer.topAnchor),
            footerRow.bottomAnchor.constraint(equalTo: footerContainer.bottomAnchor),
            footerRow.leadingAnchor.constraint(greaterThanOrEqualTo: footerContainer.leadingAnchor),
            footerRow.trailingAnchor.constraint(lessThanOrEqualTo: footerContainer.trailingAnchor),
        ])
        let snug = footerRow.widthAnchor.constraint(equalToConstant: 0)
        snug.priority = .fittingSizeLevel
        snug.isActive = true

        let bottom = UIStackView(arrangedSubviews: [divider, row, footerContainer])
        if let localWorkout { bottom.addArrangedSubview(localWorkout) }
        bottom.axis = .vertical
        bottom.spacing = 16
        bottom.setCustomSpacing(18, after: divider)
        bottom.setCustomSpacing(6, after: row)
        if localWorkout != nil { bottom.setCustomSpacing(0, after: footerContainer) }
        bottom.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(bottom)

        let readable = bottom.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -48)
        readable.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            pager.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            pager.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            pager.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            pageControl.topAnchor.constraint(equalTo: pager.bottomAnchor, constant: 4),
            pageControl.centerXAnchor.constraint(equalTo: centerXAnchor),
            bottom.topAnchor.constraint(equalTo: pageControl.bottomAnchor, constant: 12),
            bottom.centerXAnchor.constraint(equalTo: centerXAnchor),
            readable,
            bottom.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -4),
        ])
        bottom.setContentHuggingPriority(.required, for: .vertical)
        bottom.setContentCompressionResistancePriority(.required, for: .vertical)
        row.setContentHuggingPriority(.required, for: .vertical)
        footerRow.setContentHuggingPriority(.required, for: .vertical)
        footerContainer.setContentHuggingPriority(.required, for: .vertical)
        pager.setContentHuggingPriority(.defaultLow - 1, for: .vertical)
        pager.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        pageControl.setContentHuggingPriority(.required, for: .vertical)
        updateTypography()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (welcome: OnboardingView, _) in
            welcome.updateTypography()
            welcome.setNeedsLayout()
        }
    }

    private func updateTypography() {
        let isAccessibility = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        fitsViewport.isActive = !isAccessibility
        pagerHeight.isActive = isAccessibility
        scroll.isScrollEnabled = isAccessibility
        if isAccessibility {
            stopAutoAdvance()
        } else {
            scroll.setContentOffset(.zero, animated: false)
            if window != nil, !isHidden { startAutoAdvance() }
        }
        providerRow.axis = .vertical
        footerRow.axis = isAccessibility ? .vertical : .horizontal
        footerDots.forEach { $0.isHidden = isAccessibility }
        let buttons = (providerRow.arrangedSubviews + footerRow.arrangedSubviews).compactMap { $0 as? UIButton }
        buttons.forEach { button in
            button.configuration?.titleLineBreakMode = isAccessibility ? .byWordWrapping : .byTruncatingTail
            button.setNeedsUpdateConfiguration()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopAutoAdvance()
            shownPage = nil
        } else {
            show(page: currentPage)
        }
    }

    /// The slide index in view (rounded, so it flips halfway through a swipe).
    private var currentPage: Int {
        guard pager.bounds.width > 0, !order.isEmpty else { return 0 }
        let position = Int((pager.contentOffset.x / pager.bounds.width).rounded())
        return order[min(max(position, 0), order.count - 1)]
    }

    /// Reorders the pages so the current slide sits in the middle, and moves
    /// the offset with it so nothing on screen changes. Runs whenever the
    /// pager comes to rest, which makes the slides loop.
    private func recenter() {
        let width = pager.bounds.width
        // `isDecelerating` is still true inside the did-end callback, so only
        // dragging blocks this.
        guard width > 0, !order.isEmpty, !pager.isDragging else { return }
        let current = currentPage
        let middle = slides.count / 2
        let centred = slides.indices.map { (current - middle + $0 + slides.count) % slides.count }
        if centred != order {
            order = centred
            for view in pages.arrangedSubviews { pages.removeArrangedSubview(view) }
            for index in order { pages.addArrangedSubview(pageViews[index]) }
            pager.layoutIfNeeded()
        }
        jumping = true
        pager.contentOffset = CGPoint(x: CGFloat(middle) * width, y: 0)
        jumping = false
        updateTransitions()
    }

    private static func mosaics(in view: UIView) -> [IconMosaicView] {
        view.subviews.flatMap { ($0 as? IconMosaicView).map { [$0] } ?? mosaics(in: $0) }
    }

    /// How long each slide stays before the next one comes in.
    private static let slideDuration: TimeInterval = 4

    /// Moves to the next slide every few seconds until the person swipes.
    func startAutoAdvance() {
        stopAutoAdvance()
        guard !userTookOver, !UIAccessibility.isVoiceOverRunning,
              !traitCollection.preferredContentSizeCategory.isAccessibilityCategory else { return }
        autoAdvancing = true
        scheduleAdvance()
    }

    func stopAutoAdvance() {
        autoAdvancing = false
        pageControl.stopProgress()
    }

    /// Restarts the countdown for the slide in view. The page indicator runs
    /// it, so its filling capsule and the move to the next slide stay in step.
    private func scheduleAdvance() {
        guard autoAdvancing else { return }
        pageControl.startProgress(duration: Self.slideDuration) { [weak self] in
            guard let self, self.autoAdvancing, self.window != nil else { return }
            self.advance()
        }
    }

    private func slidePage(_ index: Int) -> SlidePage? {
        pageViews.indices.contains(index) ? pageViews[index] : nil
    }

    /// The auto-advance: the current slide blurs away in place and the next
    /// one builds up piece by piece, instead of sliding across.
    private func advance() {
        let next = (currentPage + 1) % slides.count
        guard let from = slidePage(currentPage) else { return }
        let duration: TimeInterval = 0.18
        from.content.blurOut(duration: duration)
        // A timer, not the animation's completion, so the jump always happens.
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self else { return }
            guard !self.userTookOver, self.window != nil else {
                self.updateTransitions()
                return
            }
            self.scroll(to: next, animated: false)
        }
    }

    private func scroll(to page: Int, animated: Bool) {
        guard let position = order.firstIndex(of: page) else { return }
        let x = CGFloat(position) * pager.bounds.width
        jumping = !animated
        pager.setContentOffset(CGPoint(x: x, y: 0), animated: animated)
        jumping = false
        if !animated {
            show(page: page, entrance: true)
            resetOffscreenDemos()
            recenter()
        }
    }

    /// Rewinds the demos on slides that are out of view, so each one builds
    /// up again the next time it comes in.
    private func resetOffscreenDemos() {
        for index in slides.indices where index != shownPage {
            slidePage(index)?.resetDemo()
            // Hidden until the slide comes back and settles again.
            slidePage(index)?.hideText()
            if index == textPage { textPage = nil }
        }
    }

    /// Plays a slide's demo each time it becomes the current one: halfway
    /// through a swipe, or on landing. The first slide and in-place advances
    /// also blur the art in; their text comes in once the slide settles.
    private func show(page: Int, entrance: Bool = false) {
        pageControl.currentPage = page
        guard shownPage != page, window != nil, pager.bounds.width > 0 else { return }
        let first = shownPage == nil
        shownPage = page
        scheduleAdvance()
        // Slides that haven't been shown yet must start without text, or the
        // first swipe would reveal it before the slide settles.
        if first { resetOffscreenDemos() }
        slidePage(page)?.play(entrance: entrance || first)
        if first || entrance { settleText() }
    }

    /// Brings the current slide's text in, once per settle.
    private func settleText() {
        let page = currentPage
        guard textPage != page, window != nil, pager.bounds.width > 0 else { return }
        textPage = page
        slidePage(page)?.playText()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        userTookOver = true
        stopAutoAdvance()
        dragStartPage = currentPage
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        pageControl.currentPage = currentPage
        updateTransitions()
        // `currentPage` rounds, so the next slide starts once it's half in.
        if !jumping { show(page: currentPage) }
    }

    /// Blurs and fades each slide by its distance from the centre of the pager.
    private func updateTransitions() {
        guard pager.bounds.width > 0 else { return }
        let position = pager.contentOffset.x / pager.bounds.width
        for (index, view) in pages.arrangedSubviews.enumerated() {
            (view as? SlidePage)?.setTransition(min(abs(position - CGFloat(index)), 1))
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if let start = dragStartPage, start != currentPage {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        dragStartPage = nil
        show(page: currentPage)
        resetOffscreenDemos()
        settleText()
        recenter()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        show(page: currentPage)
        resetOffscreenDemos()
        settleText()
        recenter()
    }

    override func layoutSubviews() {
        if pagerHeight.isActive, bounds.width > 0 {
            pagerHeight.constant = pageViews.map { $0.accessibilityHeight(width: bounds.width) }.max() ?? 0
        }
        super.layoutSubviews()
        if pager.bounds.width > 0, pager.bounds.width != laidOutWidth {
            laidOutWidth = pager.bounds.width
            recenter()
        }
        show(page: currentPage)
        updateTransitions()
    }

    // MARK: - Pages

    private static func page(for slide: Slide, index: Int, count: Int) -> SlidePage {
        let card = UIView()
        card.backgroundColor = slide.showsCard ? Theme.surface : .clear
        card.layer.cornerRadius = 32
        card.layer.cornerCurve = .continuous
        // Only a visible card clips; otherwise shadows and glass spill past it.
        card.clipsToBounds = slide.showsCard
        card.translatesAutoresizingMaskIntoConstraints = false

        let art = FitView(content: slide.art)
        let title = UILabel()
        title.text = slide.title
        title.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: 26, weight: .bold))
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.accessibilityTraits = .header
        let body = UILabel()
        body.text = slide.body
        body.font = .preferredFont(forTextStyle: .body)
        body.adjustsFontForContentSizeCategory = true
        body.textColor = .secondaryLabel
        body.numberOfLines = 0
        let text = UIStackView(arrangedSubviews: [title, body])
        text.axis = .vertical
        text.spacing = 8
        text.setContentCompressionResistancePriority(.required, for: .vertical)
        text.setContentHuggingPriority(.required, for: .vertical)
        art.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        art.setContentHuggingPriority(UILayoutPriority(1), for: .vertical)

        let content = UIStackView(arrangedSubviews: [art, text])
        content.axis = .vertical
        content.spacing = 20
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        // Without a card, text lines up with the sign-in row below.
        let inset: CGFloat = slide.showsCard ? 24 : 4
        let page = SlidePage(content: content, art: art, title: title, body: body, textInset: inset, demo: slide.demo)
        page.addSubview(card)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: page.topAnchor),
            card.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            card.centerXAnchor.constraint(equalTo: page.centerXAnchor),
            card.widthAnchor.constraint(equalTo: page.widthAnchor, constant: -40),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -26),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -inset),
        ])
        card.accessibilityElements = [title, body]
        body.accessibilityLabel = "\(slide.body) Slide \(index + 1) of \(count)."
        return page
    }

    private static func makeSlides() -> [Slide] {
        let records = Art.records()
        let setEditor = Art.setEditor(), coach = Art.coach()
        let mosaic = Art.mosaic(), widgets = Art.widgets(), together = Art.together()
        let streak = Art.streak(), map = Art.muscleMap(), community = Art.community()
        return [
            Slide(title: "Log a set in a swipe", body: "Slide the rulers to your weight and reps. No typing between sets. Give it a try.", art: setEditor.view, demo: setEditor.demo),
            Slide(title: "PRs and 1RM, automatically", body: "Every set is checked for records, with an estimated one-rep max for each lift.", art: records.view, demo: records.demo),
            Slide(title: "A coach that knows your training", body: "Ask what to train next. Coach reads your history and suggests the exercise, weight and reps for today.", art: coach.view, demo: coach.demo),
            Slide(title: "Hundreds of exercises", body: "Each one comes with a description and the muscles it works, so you know what you're training.", art: mosaic.view, demo: mosaic.demo),
            Slide(title: "Widgets that keep you going", body: "Your week, your streak and your next workout, right on your Home Screen and Lock Screen.", art: widgets.view, demo: widgets.demo),
            Slide(title: "Train together", body: "Start a session with a friend and log your sets side by side, live.", art: together.view, demo: together.demo),
            Slide(title: "Build a streak", body: "Home keeps your streak, this month's lifts and your week in view. Fill in the circles.", art: streak.view, demo: streak.demo),
            Slide(title: "See every muscle you hit", body: "The muscle map shows what you trained this week, and what you skipped.", art: map.view, demo: map.demo),
            Slide(title: "Lift with friends", body: "Follow friends, cheer on their sessions and climb the weekly podium.", art: community.view, demo: community.demo),
        ]
    }
}

/// One slide. Its content fades and shrinks a little as it moves away from
/// the centre of the pager, with nothing drawn behind it.
private final class SlidePage: UIView {
    let content: UIView
    private let art: UIView
    private let title: UILabel
    private let body: UILabel
    private let textInset: CGFloat
    private let demo: SlideDemo?

    init(content: UIView, art: UIView, title: UILabel, body: UILabel, textInset: CGFloat, demo: SlideDemo?) {
        self.content = content
        self.art = art
        self.title = title
        self.body = body
        self.textInset = textInset
        self.demo = demo
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    func accessibilityHeight(width: CGFloat) -> CGFloat {
        let size = CGSize(width: max(1, width - 40 - 2 * textInset), height: .greatestFiniteMagnitude)
        let text = ceil(title.sizeThatFits(size).height) + 8 + ceil(body.sizeThatFits(size).height)
        return text + 24 + 26 + 20 + 80
    }

    func resetDemo() { demo?.reset() }

    /// Runs the art's demo. The text always blurs in, swipe or not, with the
    /// title leading the body by a short stagger. `entrance` also blurs the
    /// art in first.
    func play(entrance: Bool) {
        demo?.reset()
        if entrance, demo == nil { art.blurIn() }
        demo?.play()
    }

    /// The title leads the body by a short stagger.
    func playText() {
        title.blurIn(delay: 0.04)
        body.blurIn(delay: 0.16)
    }

    func hideText() {
        BlurReveal.hide([title, body])
    }

    func setTransition(_ d: CGFloat) {
        content.alpha = 1 - 0.7 * d
        let scale = UIAccessibility.isReduceMotionEnabled ? 1 : 1 - 0.05 * d
        content.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}

/// Scales fixed-size artwork down to fit the space a slide has left.
private final class FitView: UIView {
    private let content: UIView
    private let size: CGSize

    init(content: UIView) {
        self.content = content
        size = content.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        super.init(frame: .zero)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.centerXAnchor.constraint(equalTo: centerXAnchor),
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        clipsToBounds = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: size.height) }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard size.width > 0, size.height > 0 else { return }
        let scale = max(min(1.25, bounds.width / size.width, bounds.height / size.height), 0.01)
        content.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}

/// Small illustrations of real Fast Gym features, built from plain views so
/// they follow light and dark mode.
@MainActor
private enum Art {
    static let width: CGFloat = 290

    static func sized(_ view: UIView, _ width: CGFloat, _ height: CGFloat) -> UIView {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: width),
            view.heightAnchor.constraint(equalToConstant: height),
        ])
        return view
    }

    static func tile(_ radius: CGFloat = 22) -> UIView {
        let view = UIView()
        view.backgroundColor = Theme.secondarySurface
        view.layer.cornerRadius = radius
        view.layer.cornerCurve = .continuous
        return view
    }

    static func text(_ string: String, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor = .label) -> UILabel {
        let label = UILabel()
        label.text = string
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        return label
    }

    static func rounded(_ string: String, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor = .label) -> UILabel {
        let label = text(string, size, weight, color)
        if let descriptor = label.font.fontDescriptor.withDesign(.rounded) {
            label.font = UIFont(descriptor: descriptor, size: size)
        }
        return label
    }

    static func symbol(_ name: String, _ size: CGFloat, _ color: UIColor, weight: UIImage.SymbolWeight = .semibold) -> UIImageView {
        let view = UIImageView(image: UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: weight)))
        view.tintColor = color
        view.contentMode = .center
        return view
    }

    /// An initials avatar; `ring` draws a gap around it so overlapping faces stay apart.
    static func avatar(_ initials: String, _ color: UIColor, size: CGFloat = 40, ring: UIColor? = nil) -> UIView {
        let label = UILabel()
        label.text = initials
        label.font = .systemFont(ofSize: size * 0.38, weight: .bold)
        label.textColor = .white
        label.textAlignment = .center
        label.backgroundColor = color
        label.layer.cornerRadius = size / 2
        label.clipsToBounds = true
        guard let ring else { return sized(label, size, size) }
        let holder = UIView()
        holder.backgroundColor = ring
        holder.layer.cornerRadius = size / 2 + 3
        place(label, in: holder, x: 3, y: 3, w: size, h: size)
        return sized(holder, size + 6, size + 6)
    }

    /// A memoji face in a circle, tinted with the podium color behind it.
    /// `ring` draws a gap around it so overlapping faces stay apart.
    static func memojiAvatar(_ asset: String, _ color: UIColor, size: CGFloat, ring: UIColor? = nil) -> UIView {
        let face = UIImageView(image: UIImage(named: asset))
        face.contentMode = .scaleAspectFill
        face.backgroundColor = color.withAlphaComponent(0.2)
        face.layer.cornerRadius = size / 2
        face.clipsToBounds = true
        face.isAccessibilityElement = false
        guard let ring else { return sized(face, size, size) }
        let holder = UIView()
        holder.backgroundColor = ring
        holder.layer.cornerRadius = size / 2 + 3
        place(face, in: holder, x: 3, y: 3, w: size, h: size)
        return sized(holder, size + 6, size + 6)
    }

    static func place(_ view: UIView, in parent: UIView, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) {
        view.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: x),
            view.topAnchor.constraint(equalTo: parent.topAnchor, constant: y),
            view.widthAnchor.constraint(equalToConstant: w),
            view.heightAnchor.constraint(equalToConstant: h),
        ])
    }

    static func vstack(_ views: [UIView], spacing: CGFloat, alignment: UIStackView.Alignment = .leading) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical
        stack.spacing = spacing
        stack.alignment = alignment
        return stack
    }

    static func hstack(_ views: [UIView], spacing: CGFloat, alignment: UIStackView.Alignment = .center) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .horizontal
        stack.spacing = spacing
        stack.alignment = alignment
        return stack
    }

    // The real widgets at their iPhone sizes, stacked like a phone: the
    // Training Streak Lock Screen widgets centered on top, then the small
    // Weekly Body Map and Training Calendar side by side. Colors and type
    // follow FastGymWidgets; the tiles are Liquid Glass straight on the page.
    // They blur in one by one, then the streak days, muscles and calendar
    // days fill in.
    static func widgets() -> (view: UIView, demo: SlideDemo) {
        let small: CGFloat = 158, gap: CGFloat = 22
        let total = small * 2 + gap
        let root = UIView()

        let lockWidth: CGFloat = 72 + 12 + 170
        let lockX = (total - lockWidth) / 2
        let circular = lockStreakCircular(), rectangular = lockStreak()
        place(circular, in: root, x: lockX, y: 0, w: 72, h: 72)
        place(rectangular, in: root, x: lockX + 84, y: 0, w: 170, h: 72)

        let homeY: CGFloat = 72 + 26
        let mapSmall = widgetTile()
        let mapCaption = rounded("21 sets this week", 12, .semibold, WidgetLook.secondaryText)
        mapCaption.textAlignment = .center
        let canvas = widgetBodyMap()
        place(canvas, in: mapSmall, x: 16, y: 14, w: small - 32, h: 106)
        place(mapCaption, in: mapSmall, x: 8, y: 126, w: small - 16, h: 16)
        place(mapSmall, in: root, x: 0, y: homeY, w: small, h: small)

        let calendar = widgetTile()
        place(trainingCalendar(width: small - 32, height: small - 32), in: calendar, x: 16, y: 16, w: small - 32, h: small - 32)
        place(calendar, in: root, x: small + gap, y: homeY, w: small, h: small)

        let tiles = [circular, rectangular, mapSmall, calendar]
        let dots = tagged(Tag.streakDay, in: rectangular)
        let days = tagged(Tag.calendarDay, in: calendar)
        let clock = DemoClock()
        let demo = SlideDemo(reset: { [weak canvas] in
            clock.cancel()
            BlurReveal.hide(tiles)
            unpop(dots + days)
            canvas?.setUsage(regions: [:], targets: nil, animated: false)
        }, play: { [weak canvas] in
            BlurReveal.stagger(tiles, interval: 0.07)
            for (index, dot) in dots.enumerated() { pop(dot, delay: 0.25 + Double(index) * 0.06) }
            clock.after(0.3) { canvas?.setUsage(regions: widgetRegions, targets: nil, animated: true) }
            for (index, day) in days.enumerated() { pop(day, delay: 0.35 + Double(index) * 0.04) }
        })
        return (sized(root, total, homeY + small), demo)
    }

    /// Tags that let the demo find pieces built deep inside the widgets.
    private enum Tag {
        static let streakDay = 7701
        static let calendarDay = 7702
    }

    private static func tagged(_ tag: Int, in view: UIView) -> [UIView] {
        view.subviews.flatMap { ($0.tag == tag ? [$0] : []) + tagged(tag, in: $0) }
    }

    private enum WidgetLook {
        /// `WidgetPalette.secondaryText`.
        static let secondaryText = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.70, green: 0.715, blue: 0.735, alpha: 1)
                : UIColor(red: 0.219, green: 0.219, blue: 0.219, alpha: 0.7)
        }
        /// `WidgetPalette.body`: untrained muscles.
        static let body = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.31, green: 0.36, blue: 0.45, alpha: 1)
                : UIColor(red: 0.86, green: 0.875, blue: 0.89, alpha: 1)
        }
        /// The calendar widget's accent: SGym green, or the picked activity color.
        static var calendarAccent: UIColor {
            WeeklyProgress.usesDefaultActivityColor
                ? UIColor(red: 0x30 / 255, green: 0xA3 / 255, blue: 0x2E / 255, alpha: 1)
                : WeeklyProgress.bodyMapColor(level: 1)
        }
    }

    /// A Home Screen widget on Liquid Glass, tinted with `WidgetPalette.surface`.
    private static func widgetTile() -> UIView {
        glassTile(radius: 22)
    }

    /// A rounded Liquid Glass tile (a translucent fill before iOS 26). Add
    /// content to the returned view; the glass stays behind it.
    private static func glassTile(radius: CGFloat, tint: UIColor? = nil) -> UIView {
        let tile = UIView()
        let glass: UIView
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect()
            effect.tintColor = tint
            glass = UIVisualEffectView(effect: effect)
        } else {
            glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
        }
        glass.layer.cornerRadius = radius
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        glass.frame = tile.bounds
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tile.addSubview(glass)
        return tile
    }

    /// Re-tints a `glassTile`; inside an animation block the tint fades.
    static func tintGlass(_ tile: UIView, _ color: UIColor?) {
        guard let glass = tile.subviews.first as? UIVisualEffectView else { return }
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect()
            effect.tintColor = color
            glass.effect = effect
        } else {
            glass.contentView.backgroundColor = color
        }
    }

    private static func widgetBodyMap() -> BodyMapCanvasView {
        let canvas = BodyMapCanvasView()
        canvas.fill = 1
        canvas.inactiveColor = WidgetLook.body
        canvas.setUsage(regions: widgetRegions, targets: nil, animated: false)
        return canvas
    }

    private static var widgetRegions: [Int: WeeklyProgress.Region] {
        var regions: [Int: WeeklyProgress.Region] = [:]
        for (ids, activity) in [([2], 3.0), ([1], 2.2), ([7], 2.6), ([13], 2.0), ([4, 15], 1.2), ([3, 6], 0.8)] {
            for id in ids { regions[id] = WeeklyProgress.Region(sets: 3, activity: activity) }
        }
        return regions
    }

    /// The small Training Calendar widget: this month, trained days filled.
    private static func trainingCalendar(width: CGFloat, height: CGFloat) -> UIView {
        let root = UIView()
        let calendar = Calendar.current
        let today = Date()
        let accent = WidgetLook.calendarAccent
        let trained = Set([0, 1, 2, 3, 5, 7, 8, 10, 12, 14].compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today).map { calendar.startOfDay(for: $0) }
        })

        let month = rounded(today.formatted(.dateTime.month(.wide)), 13, .semibold)
        place(month, in: root, x: 0, y: 0, w: width - 40, h: 17)
        let flame = symbol("flame.fill", 10, accent)
        let streak = rounded("4", 12, .semibold, accent)
        streak.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let streakRow = hstack([flame, streak], spacing: 2)
        streakRow.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(streakRow)
        NSLayoutConstraint.activate([
            streakRow.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            streakRow.centerYAnchor.constraint(equalTo: root.topAnchor, constant: 9),
        ])

        guard let interval = calendar.dateInterval(of: .month, for: today),
              let dayCount = calendar.range(of: .day, in: .month, for: today)?.count else { return root }
        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        let rows = Int(ceil(Double(leading + dayCount) / 7))
        let spacing: CGFloat = 2
        let cell = (width - spacing * 6) / 7
        let top: CGFloat = 23
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        for column in 0..<7 {
            let label = rounded(symbols[(calendar.firstWeekday - 1 + column) % 7], 8, .semibold, WidgetLook.secondaryText)
            label.textAlignment = .center
            place(label, in: root, x: CGFloat(column) * (cell + spacing), y: top, w: cell, h: 10)
        }
        let rowHeight = (height - top - 10 - spacing * CGFloat(rows)) / CGFloat(rows)
        let size = min(cell, rowHeight)
        for day in 0..<dayCount {
            guard let date = calendar.date(byAdding: .day, value: day, to: interval.start) else { continue }
            let slot = leading + day
            let x = CGFloat(slot % 7) * (cell + spacing) + (cell - size) / 2
            let y = top + 10 + spacing + CGFloat(slot / 7) * (rowHeight + spacing) + (rowHeight - size) / 2
            let isTrained = trained.contains(calendar.startOfDay(for: date))
            let isToday = calendar.isDate(date, inSameDayAs: today)
            let circle = UIView()
            circle.layer.cornerRadius = size / 2
            if isTrained {
                circle.backgroundColor = accent
                circle.tag = Tag.calendarDay
            } else if isToday {
                circle.layer.borderWidth = 1.5
                circle.layer.borderColor = accent.cgColor
            }
            let number = rounded("\(day + 1)", max(8, size * 0.45), isTrained || isToday ? .bold : .medium,
                                 isTrained ? .white : WidgetLook.secondaryText.withAlphaComponent(date > today ? 0.45 : 1))
            number.textAlignment = .center
            number.adjustsFontSizeToFitWidth = true
            number.minimumScaleFactor = 0.6
            place(number, in: circle, x: 0, y: 0, w: size, h: size)
            place(circle, in: root, x: x, y: y, w: size, h: size)
        }
        return root
    }

    /// The round Training Streak widget: a flame over the day count.
    private static func lockStreakCircular() -> UIView {
        let root = glassTile(radius: 36)
        let number = rounded("4", 26, .bold)
        number.font = .monospacedDigitSystemFont(ofSize: 26, weight: .bold).withDesign(.rounded)
        let stack = vstack([symbol("flame.fill", 13, .label), number], spacing: -1, alignment: .center)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])
        return root
    }

    /// The rectangular Training Streak widget: the streak, then this week's
    /// workout days with today ringed.
    private static func lockStreak() -> UIView {
        let root = glassTile(radius: 18)
        let flame = symbol("flame.fill", 15, .label)
        flame.setContentHuggingPriority(.required, for: .horizontal)
        let number = rounded("4", 22, .bold)
        number.setContentHuggingPriority(.required, for: .horizontal)
        let label = rounded("days streak", 15, .semibold, .secondaryLabel)
        let header = hstack([flame, number, label], spacing: 5, alignment: .center)
        place(header, in: root, x: 14, y: 10, w: 142, h: 26)

        let calendar = Calendar.current
        let today = Date()
        let trained = Set([0, 1, 2, 3, 5].compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today).map { calendar.startOfDay(for: $0) }
        })
        let start = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        // Dots run edge to edge under the header: the first starts where the
        // flame starts and the last ends at the same inset on the right.
        let dotStep = (170 - 28 - 13) / 6.0
        for index in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: index, to: start) else { continue }
            let x = 14 + CGFloat(index) * dotStep
            let dot = UIView()
            dot.layer.cornerRadius = 6.5
            if trained.contains(calendar.startOfDay(for: day)) {
                dot.backgroundColor = .label
                dot.tag = Tag.streakDay
            } else {
                dot.backgroundColor = UIColor.label.withAlphaComponent(0.18)
                if calendar.isDate(day, inSameDayAs: today) {
                    dot.layer.borderWidth = 1.5
                    dot.layer.borderColor = UIColor.label.cgColor
                }
            }
            place(dot, in: root, x: x, y: 41, w: 13, h: 13)
            let letter = rounded(calendar.veryShortStandaloneWeekdaySymbols[calendar.component(.weekday, from: day) - 1], 8, .semibold, .secondaryLabel)
            letter.textAlignment = .center
            place(letter, in: root, x: x - 4, y: 56, w: 21, h: 10)
        }
        return root
    }

    // MARK: - Motion for the demos

    static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Shrinks views away so `pop` can spring them back.
    static func unpop(_ views: [UIView]) {
        for view in views {
            view.layer.removeAllAnimations()
            view.alpha = 0
            view.transform = reduceMotion ? .identity : CGAffineTransform(scaleX: 0.4, y: 0.4)
        }
    }

    static func pop(_ view: UIView, delay: TimeInterval) {
        UIView.animate(withDuration: reduceMotion ? 0.2 : 0.4, delay: delay, usingSpringWithDamping: 0.6,
                       initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            view.alpha = 1
            view.transform = .identity
        }
    }

    /// Squashes a bar down to its baseline so `grow` can raise it.
    static func collapse(_ view: UIView, height: CGFloat) {
        view.layer.removeAllAnimations()
        if reduceMotion {
            view.alpha = 0
            view.transform = .identity
        } else {
            view.alpha = 1
            view.transform = CGAffineTransform(translationX: 0, y: height / 2).scaledBy(x: 1, y: 0.02)
        }
    }

    static func grow(_ view: UIView, delay: TimeInterval) {
        UIView.animate(withDuration: reduceMotion ? 0.2 : 0.45, delay: delay, usingSpringWithDamping: 0.8,
                       initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            view.alpha = 1
            view.transform = .identity
        }
    }

    /// Ticks a label through whole numbers, slowing down near the end.
    static func count(_ label: UILabel, from: Int, to: Int, delay: TimeInterval, duration: TimeInterval,
                      clock: DemoClock, format: @escaping (Int) -> String) {
        label.text = format(from)
        let steps = max(to - from, 1)
        for step in 1...steps {
            let progress = Double(step) / Double(steps)
            let eased = 1 - pow(1 - progress, 2)
            clock.after(delay + duration * eased) { label.text = format(from + step) }
        }
    }

    /// A floating Liquid Glass label pill, like the chips around the muscle map.
    static func chip(_ string: String, dot: UIColor) -> UIView {
        let pill = glassTile(radius: 14)
        let mark = UIView()
        mark.backgroundColor = dot
        mark.layer.cornerRadius = 3.5
        let label = text(string, 12, .semibold)
        let stack = hstack([sized(mark, 7, 7), label], spacing: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: pill.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -6),
        ])
        pill.translatesAutoresizingMaskIntoConstraints = false
        return pill
    }

    // A live partner session: sets land one by one as you both log them.
    static func together() -> (view: UIView, demo: SlideDemo) {
        let root = UIView()
        let you = memojiAvatar("MemojiYou", .systemIndigo, size: 46, ring: Theme.pageBackground)
        let friend = memojiAvatar("MemojiMax", .systemPink, size: 46, ring: Theme.pageBackground)
        place(you, in: root, x: 15, y: 15, w: 52, h: 52)
        place(friend, in: root, x: 45, y: 15, w: 52, h: 52)
        let names = text("You & Max", 17, .bold)
        place(names, in: root, x: 106, y: 20, w: 150, h: 22)
        let liveDot = symbol("circle.fill", 8, .systemGreen)
        let live = hstack([liveDot, text("Training now · 32 min", 13, .medium, .secondaryLabel)], spacing: 6)
        place(live, in: root, x: 106, y: 43, w: 170, h: 18)

        let rows: [(String, String, UIColor, String)] = [
            ("MemojiYou", "Bench press", .systemIndigo, "8 @ 176 lb"),
            ("MemojiMax", "Bench press", .systemPink, "10 @ 154 lb"),
            ("MemojiYou", "Incline press", .systemIndigo, "12 @ 66 lb"),
        ]
        var lines: [UIView] = []
        var checks: [UIView] = []
        for (index, row) in rows.enumerated() {
            let y = 82 + CGFloat(index) * 52
            let line = glassTile(radius: 22)
            place(line, in: root, x: 12, y: y, w: 266, h: 44)
            let badge = memojiAvatar(row.0, row.2, size: 28)
            place(badge, in: line, x: 10, y: 8, w: 28, h: 28)
            let name = text(row.1, 15, .semibold)
            place(name, in: line, x: 48, y: 12, w: 110, h: 20)
            let value = rounded(row.3, 15, .bold)
            value.textAlignment = .right
            place(value, in: line, x: 140, y: 12, w: 90, h: 20)
            let check = symbol("checkmark.circle.fill", 17, Theme.accent)
            place(check, in: line, x: 236, y: 10, w: 24, h: 24)
            lines.append(line)
            checks.append(check)
        }
        let demo = SlideDemo(reset: {
            BlurReveal.hide(lines)
            unpop(checks)
            liveDot.layer.removeAnimation(forKey: "pulse")
        }, play: {
            for (index, line) in lines.enumerated() {
                let delay = 0.08 + Double(index) * 0.22
                line.blurIn(delay: delay)
                pop(checks[index], delay: delay + 0.2)
            }
            guard !reduceMotion else { return }
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.25
            pulse.duration = 0.8
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            liveDot.layer.add(pulse, forKey: "pulse")
        })
        return (sized(root, width, 248), demo)
    }

    // The top of Home, as it is: the Streak, This month and Weekly cards,
    // then this week's calendar. The cards blur in and their numbers roll up
    // to a made-up month of training.
    static func streak() -> (view: UIView, demo: SlideDemo) {
        let homeWidth: CGFloat = 360
        let strip = HomeHighlightsStripView()
        let week = HomeWeekCalendarView()
        week.isUserInteractionEnabled = false
        strip.isUserInteractionEnabled = false

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        // Most days of the last three weeks, so this week's circles light up.
        let trained = [0, 1, 2, 4, 5, 6, 8, 9, 11, 12, 13, 15, 16, 18]
        let days = trained.compactMap { offset -> CalendarSummary.Day? in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return CalendarSummary.Day(date: formatter.string(from: date), count: 1, sessionIds: ["onboarding-\(offset)"])
        }
        let full = CalendarSummary(sessions: days, streak: 3, totalSessions: days.count)
        let empty = CalendarSummary(sessions: [], streak: 0, totalSessions: 0)
        strip.update(summary: empty, month: today, animated: false)
        week.update(summary: full)

        let stack = UIStackView(arrangedSubviews: [strip, week])
        stack.axis = .vertical
        stack.spacing = HomeSpacing.itemGap
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = UIView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ])
        let height = stack.systemLayoutSizeFitting(
            CGSize(width: homeWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height

        let clock = DemoClock()
        let demo = SlideDemo(reset: {
            clock.cancel()
            BlurReveal.hide([strip, week])
            strip.update(summary: empty, month: today, animated: false)
        }, play: {
            BlurReveal.stagger([strip, week], delay: 0.05, interval: 0.12)
            // The numbers roll once the cards are in.
            clock.after(0.3) { strip.update(summary: full, month: today, animated: true) }
        })
        return (sized(root, homeWidth, ceil(height)), demo)
    }

    // The real body map fills in, then chips call out what you hit and missed.
    static func muscleMap() -> (view: UIView, demo: SlideDemo) {
        let canvas = BodyMapCanvasView()
        canvas.backgroundColor = .clear
        canvas.followsAppAnatomy = true
        // A white body reads clearly on the light page; dark mode keeps the
        // map's own gray.
        canvas.inactiveColor = UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.34, green: 0.37, blue: 0.43, alpha: 1) : .white }
        typealias Region = WeeklyProgress.Region
        var regions: [Int: Region] = [:]
        for (ids, activity) in [([1, 2], 3.0), ([4, 5, 8], 2.4), ([3], 2.0), ([12, 13, 14], 2.6), ([7, 15, 17], 1.4), ([6], 1.1), ([10, 11], 0.7)] {
            for id in ids { regions[id] = Region(sets: 3, activity: activity) }
        }
        let root = sized(UIView(), width, 250)
        place(canvas, in: root, x: 14, y: 14, w: width - 28, h: 222)

        let strong = WeeklyProgress.bodyMapColor(level: 1)
        let medium = WeeklyProgress.bodyMapColor(level: 0.6)
        let chips: [(String, UIColor, Bool, CGFloat)] = [
            ("Chest · 12 sets", strong, false, 6),
            ("Back · 9 sets", strong, true, 26),
            ("Quads · 8 sets", medium, false, 196),
            ("Calves skipped", .tertiaryLabel, true, 216),
        ]
        var pills: [UIView] = []
        for (label, color, trailing, y) in chips {
            let pill = chip(label, dot: color)
            root.addSubview(pill)
            NSLayoutConstraint.activate([
                pill.topAnchor.constraint(equalTo: root.topAnchor, constant: y),
                trailing ? pill.trailingAnchor.constraint(equalTo: root.trailingAnchor)
                         : pill.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            ])
            pills.append(pill)
        }
        let demo = SlideDemo(reset: { [weak canvas] in
            canvas?.setUsage(regions: [:], targets: nil, animated: false)
            BlurReveal.hide(pills)
        }, play: { [weak canvas] in
            canvas?.setUsage(regions: regions, targets: nil, animated: true)
            BlurReveal.stagger(pills, delay: 0.25, interval: 0.07)
        })
        return (root, demo)
    }

    // The SGym dumbbell drawn ASCII-art style, with exercise icons for characters.
    static func mosaic() -> (view: UIView, demo: SlideDemo) {
        let icons = ["absmachine", "barbell", "barbellrow", "bench", "benchpress", "bodyweight", "bouldering", "cable",
                     "cablelateralraise", "cablerow", "calfextensionmachine", "dipstation", "facepull",
                     "forearmbarbellcurl", "glutelift", "hammercurl", "hipabductionadduction", "inclinedumbbellpress",
                     "kettlebell", "kneelingsinglecablelatpulldown", "lateraldumbbellraise", "latpulldown", "legcurl",
                     "legextension", "legpress", "machine", "overheadpress", "pecdeck", "pullupbar",
                     "seatedoverheadshoulderpress", "singlearmdumbbellpreachercurl", "singlearmmtsrow", "smithmachine",
                     "squat", "stretch", "tricepoverheadextension", "weightedhangs"].map { "ExerciseIcons/\($0)" }
        // The S on the dumbbell's face comes from a mask drawn over the logo.
        let mosaic = IconMosaicView(image: UIImage(named: "OnboardingLogo") ?? UIImage(), columns: 40, icons: icons,
                                    accentMask: UIImage(named: "OnboardingLogoS"))
        mosaic.coloring = .ink
        #if DEBUG
        // -FastGymMosaicColoring <0-4> tries the other color styles.
        if UserDefaults.standard.object(forKey: "FastGymMosaicColoring") != nil,
           let style = IconMosaicView.Coloring(rawValue: UserDefaults.standard.integer(forKey: "FastGymMosaicColoring")) {
            mosaic.coloring = style
        }
        #endif
        // Much wider than the other art: the head fills the screen and the
        // handle runs off the left edge. The box is smaller than the mosaic so
        // the slide doesn't shrink it to fit; the picture spills past it at
        // the top and sides, and a clipping frame cuts it off at the bottom
        // with a short fade so it stays clear of the title.
        let side: CGFloat = 370, spill: CGFloat = 200, bottom: CGFloat = 280
        let root = sized(UIView(), width, 290)
        let crop = UIView()
        crop.clipsToBounds = true
        place(crop, in: root, x: -spill, y: -spill, w: width + spill * 2, h: spill + bottom)
        let fade = CAGradientLayer()
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        fade.locations = [0, NSNumber(value: Double((spill + bottom - 44) / (spill + bottom))), 1]
        fade.frame = CGRect(x: 0, y: 0, width: width + spill * 2, height: spill + bottom)
        crop.layer.mask = fade
        place(mosaic, in: crop, x: spill + (width - side) / 2 + 4, y: spill + 320 - side * 0.97, w: side, h: side)
        mosaic.transform = CGAffineTransform(rotationAngle: -8.51 * .pi / 180)
        let demo = SlideDemo(reset: { [weak mosaic] in mosaic?.reset() },
                             play: { [weak mosaic] in mosaic?.play() })
        return (root, demo)
    }

    // The Community list's real podium: gold, silver and bronze pedestals
    // rise 3rd, 2nd, 1st and the people pop in on top, crown on the winner.
    static func community() -> (view: UIView, demo: SlideDemo) {
        let podium = CommunityPodiumView()
        podium.isUserInteractionEnabled = false
        podium.configure([
            PodiumPlace(userId: "you", name: "You", imageUrl: nil, detail: "48 sessions", isSelf: true, image: UIImage(named: "MemojiYou")),
            PodiumPlace(userId: "anna", name: "Anna", imageUrl: nil, detail: "44 sessions", isSelf: false, image: UIImage(named: "MemojiAnna")),
            PodiumPlace(userId: "max", name: "Max", imageUrl: nil, detail: "39 sessions", isSelf: false, image: UIImage(named: "MemojiMax")),
        ])
        let root = UIView()
        podium.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(podium)
        NSLayoutConstraint.activate([
            podium.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            podium.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            podium.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        let podiumWidth: CGFloat = 300
        let height = podium.systemLayoutSizeFitting(
            CGSize(width: podiumWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        let demo = SlideDemo(reset: {
            podium.layer.removeAllAnimations()
            podium.alpha = 0
        }, play: {
            podium.alpha = 1
            podium.playEntrance()
        })
        return (sized(root, podiumWidth, ceil(height)), demo)
    }

    // The real set editor: the weight ruler slides up to a heavier load, then
    // the reps follow. The rulers stay live, so the person can scrub them too.
    static func setEditor() -> (view: UIView, demo: SlideDemo) {
        let root = UIView()
        let header = UnevenRoundedView()
        header.fillColor = .fitnessRulerBackground
        header.radii = (SetRowView.outerRadius, SetRowView.innerRadius)
        let icon = symbol("dumbbell.fill", 16, .fitnessRulerAccent)
        let name = rounded("Bench press", 18, .semibold)
        let number = rounded("Set 2", 15, .semibold, .secondaryLabel)
        let row = hstack([icon, name, UIView(), number], spacing: 10)
        row.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(row)

        let composer = RulerSetComposer()
        composer.allowsTyping = false
        let stack = UIStackView(arrangedSubviews: [header, composer])
        stack.axis = .vertical
        stack.spacing = SetRowView.rulerGap
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: 52),
            row.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 18),
            row.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -18),
            row.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        let height = stack.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height

        // Round numbers in the person's unit: 60 → 80 kg, or 135 → 185 lb.
        let unit = WeightUnit.current
        let start = unit.pounds(fromDisplayed: unit == .kilograms ? 60 : 135)
        let target = unit.pounds(fromDisplayed: unit == .kilograms ? 80 : 185)
        // A made-up past, local to this preview, so the rulers show their
        // markers: clocks on the last session's weights, a trophy on the best
        // weight, and on the reps ruler last time's reps and the best at the
        // selected weight. The demo lands on 185 lb × 8, matching that best.
        let kg = unit == .kilograms
        func sample(_ weight: Double, _ reps: Double) -> HistorySet {
            HistorySet(kind: "strength", reps: reps, weight: unit.pounds(fromDisplayed: weight))
        }
        let now = Date()
        composer.setHistory([
            HistorySession(date: now.addingTimeInterval(-3 * 86_400), sets: [
                sample(kg ? 80 : 185, 6), sample(kg ? 75 : 180, 8), sample(kg ? 70 : 175, 8),
            ]),
            HistorySession(date: now.addingTimeInterval(-10 * 86_400), sets: [
                sample(kg ? 85 : 195, 3), sample(kg ? 80 : 185, 8),
            ]),
        ])
        let clock = DemoClock()
        // Once the person touches the rulers, the demo leaves them alone.
        composer.addGestureRecognizer(TouchDownRecognizer { clock.cancel() })
        let demo = SlideDemo(reset: { [weak composer] in
            clock.cancel()
            composer?.set(weight: start, reps: 5, notify: false, feedback: false)
        }, play: {
            clock.after(0.35) { [weak composer] in
                composer?.set(weight: target, reps: 5, animated: true, notify: false, feedback: false)
            }
            clock.after(1.4) { [weak composer] in
                composer?.set(weight: target, reps: 8, animated: true, notify: false, feedback: false)
            }
        })
        return (sized(root, width, ceil(height)), demo)
    }

    // A Coach exchange built from the chat's own pieces: the black question
    // bubble, a typing beat, the answer, then Coach's exercise suggestion
    // rows with their "Make it a workout" pill.
    static func coach() -> (view: UIView, demo: SlideDemo) {
        let chatWidth: CGFloat = 320

        let question = CoachUserBubbleView()
        question.configure("What should I train today?")
        question.isUserInteractionEnabled = false

        // The answer and the typing dots share a spot; the answer replaces them.
        let answerBox = UIView()
        let answer = CoachStyle.label("Your back is behind this week. Let's pull today.",
                                      font: .systemFont(ofSize: 16), lines: 0)
        answerBox.pin(answer)
        var dots: [UIView] = []
        for index in 0..<3 {
            let dot = UIView()
            dot.backgroundColor = .tertiaryLabel
            dot.layer.cornerRadius = 4
            place(dot, in: answerBox, x: 2 + CGFloat(index) * 13, y: 8, w: 8, h: 8)
            dots.append(dot)
        }

        let unit = WeightUnit.current
        func load(_ kg: Int, _ lb: Int) -> String { unit == .kilograms ? "\(kg)kg" : "\(lb)lb" }
        let items: [[String: String]] = [
            ["name": "Barbell row", "icon": "ExerciseIcons/barbellrow", "exerciseType": "strength",
             "dose": "3 × 8@\(load(60, 135))", "why": "Back is 6 sets short this week."],
            ["name": "Lat pulldown", "icon": "ExerciseIcons/latpulldown", "exerciseType": "strength",
             "dose": "3 × 10@\(load(55, 120))", "why": "Every rep last time, so up a step."],
        ]
        let json = try? JSONSerialization.data(withJSONObject: ["title": "Picked for today", "items": items])
        let suggestions: UIView
        if let json, let block = try? JSONDecoder().decode(CoachExerciseListBlock.self, from: json) {
            let noActions = CoachCardActions(
                openSession: { _ in }, addableExercise: { _, _ in nil }, addExercise: { _ in false },
                hasActiveWorkout: { false }, importPlan: { _ in [] }, openWorkout: {})
            suggestions = CoachExerciseSuggestionsView(block: block, actions: noActions)
        } else {
            suggestions = UIView()
        }
        suggestions.isUserInteractionEnabled = false

        let stack = CoachStyle.stack([question, answerBox, suggestions], spacing: 14)
        stack.setCustomSpacing(18, after: question)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = UIView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ])
        let height = stack.systemLayoutSizeFitting(
            CGSize(width: chatWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height

        let clock = DemoClock()
        let demo = SlideDemo(reset: {
            clock.cancel()
            BlurReveal.hide([question, answer, suggestions])
            unpop(dots)
        }, play: {
            question.blurIn(delay: 0.05)
            for (index, dot) in dots.enumerated() {
                pop(dot, delay: 0.35 + Double(index) * 0.06)
                UIView.animate(withDuration: 0.45, delay: 0.65 + Double(index) * 0.15,
                               options: [.autoreverse, .repeat, .allowUserInteraction, .curveEaseInOut]) {
                    dot.transform = CGAffineTransform(translationX: 0, y: -4)
                }
            }
            clock.after(1.1) {
                for dot in dots {
                    dot.layer.removeAllAnimations()
                    UIView.animate(withDuration: 0.15) { dot.alpha = 0 }
                }
                answer.blurIn()
            }
            clock.after(1.4) {
                suggestions.alpha = 1
                (suggestions as? CoachExerciseSuggestionsView)?.reveal()
            }
        })
        return (sized(root, chatWidth, ceil(height)), demo)
    }

    // The exercise page's real history chart: sessions climb to today's
    // record, marked in amber with its trophy, and the PR toast drops in.
    static func records() -> (view: UIView, demo: SlideDemo) {
        let chartWidth: CGFloat = 340
        let unit = WeightUnit.current
        let kg = unit == .kilograms
        func set(_ weight: Double, _ reps: Double) -> HistorySet {
            HistorySet(kind: "strength", reps: reps, weight: unit.pounds(fromDisplayed: weight))
        }
        // Two days back, so the caption reads like a real past session.
        let now = Date().addingTimeInterval(-2 * 86_400)
        // Newest first, as the exercise page loads it: a steady climb.
        let steps: [(Double, Double)] = kg ? [(95, 85), (90, 80), (85, 75), (80, 70)] : [(205, 185), (195, 175), (185, 165), (175, 155)]
        let history = steps.enumerated().map { index, step in
            HistorySession(date: now.addingTimeInterval(-Double(index + 1) * 7 * 86_400),
                           sets: [set(step.1, 8), set(step.0, 5)])
        }
        let record = [set(kg ? 85 : 185, 8), set(kg ? 100 : 215, 5)]
        let previousBest = history[0].sets[1].weight

        let chart = HistoryChartView()
        chart.setHistory([HistorySession(date: now, sets: record)] + history, kind: "strength")
        chart.isUserInteractionEnabled = false
        let chartHeight = chart.systemLayoutSizeFitting(
            CGSize(width: chartWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height

        // SGym's personal-record toast, as it slides down over a workout.
        let toast = glassTile(radius: 28)
        let trophy = UIImageView(image: UIImage(systemName: "trophy.fill"))
        trophy.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)
        trophy.tintColor = HistoryChartView.recordTint
        trophy.setContentHuggingPriority(.required, for: .horizontal)
        let title = UILabel()
        title.text = "You beat your PR!"
        title.font = HistoryChartView.rounded(17, .bold)
        let message = UILabel()
        message.text = "\(WeightUnit.text(record[1].weight)) · Previous best: \(WeightUnit.text(previousBest))"
        message.font = HistoryChartView.rounded(14, .medium)
        message.textColor = .secondaryLabel
        message.adjustsFontSizeToFitWidth = true
        message.minimumScaleFactor = 0.8
        let words = vstack([title, message], spacing: 2)
        let row = hstack([trophy, words], spacing: 14)
        row.translatesAutoresizingMaskIntoConstraints = false
        toast.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: toast.topAnchor, constant: 14),
            row.bottomAnchor.constraint(equalTo: toast.bottomAnchor, constant: -14),
            row.leadingAnchor.constraint(equalTo: toast.leadingAnchor, constant: 20),
            row.trailingAnchor.constraint(lessThanOrEqualTo: toast.trailingAnchor, constant: -20),
        ])
        let toastHeight: CGFloat = 72

        let root = UIView()
        // The chart's own 30 pt inset already lines its bars up with the toast.
        place(chart, in: root, x: -14, y: toastHeight + 4, w: chartWidth + 28, h: ceil(chartHeight))
        place(toast, in: root, x: 0, y: 0, w: chartWidth, h: toastHeight)

        let clock = DemoClock()
        let demo = SlideDemo(reset: {
            clock.cancel()
            BlurReveal.hide([chart])
            toast.layer.removeAllAnimations()
            toast.alpha = 0
            toast.transform = .identity
        }, play: {
            chart.blurIn(delay: 0.05)
            clock.after(0.55) {
                let reduce = reduceMotion
                toast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: -24).scaledBy(x: 0.92, y: 0.92)
                UIView.animate(springDuration: reduce ? 0.2 : 0.45, bounce: reduce ? 0 : 0.25) {
                    toast.alpha = 1
                    toast.transform = .identity
                }
            }
        })
        return (sized(root, chartWidth, toastHeight + 4 + ceil(chartHeight)), demo)
    }
}

/// A replayable animation for a slide's art: `reset` puts it back at its
/// starting point and `play` runs it from there.
@MainActor
private struct SlideDemo {
    let reset: () -> Void
    let play: () -> Void
}

/// Page dots where the current slide is a long capsule. While the slides
/// advance on their own, the capsule fills up to show how long is left.
private final class SlideProgressIndicator: UIView {
    var onSelect: ((Int) -> Void)?
    var numberOfPages = 0 { didSet { rebuild() } }
    var currentPage = 0 {
        didSet {
            guard currentPage != oldValue else { return }
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.35, delay: 0,
                           usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.layoutTracks()
            }
            refreshFill()
            accessibilityValue = "Slide \(currentPage + 1) of \(numberOfPages)"
        }
    }

    private static let dot: CGFloat = 7
    private static let current: CGFloat = 26
    private static let spacing: CGFloat = 8
    private var tracks: [UIView] = []
    private var fills: [UIView] = []
    /// Set while the current capsule is counting down.
    private var countdown: (start: CFTimeInterval, duration: TimeInterval, done: () -> Void)?
    private var displayLink: CADisplayLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityLabel = "Slides"
        accessibilityTraits = .adjustable
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize {
        let count = CGFloat(max(numberOfPages, 1))
        // Tall enough to tap comfortably.
        return CGSize(width: (count - 1) * (Self.dot + Self.spacing) + Self.current, height: 26)
    }

    private func rebuild() {
        tracks.forEach { $0.removeFromSuperview() }
        tracks = []
        fills = []
        for _ in 0..<numberOfPages {
            let track = UIView()
            track.backgroundColor = .tertiaryLabel
            track.layer.cornerRadius = Self.dot / 2
            track.layer.cornerCurve = .continuous
            track.clipsToBounds = true
            track.isUserInteractionEnabled = false
            let fill = UIView()
            fill.backgroundColor = .label
            track.addSubview(fill)
            addSubview(track)
            tracks.append(track)
            fills.append(fill)
        }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
        accessibilityValue = "Slide \(currentPage + 1) of \(numberOfPages)"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutTracks()
    }

    private func layoutTracks() {
        var x = (bounds.width - intrinsicContentSize.width) / 2
        for (index, track) in tracks.enumerated() {
            let width = index == currentPage ? Self.current : Self.dot
            track.frame = CGRect(x: x, y: (bounds.height - Self.dot) / 2, width: width, height: Self.dot)
            x += width + Self.spacing
        }
        refreshFill()
    }

    /// Fills the current capsule by how much of the countdown has run, or
    /// completely when there's none; the other dots stay empty.
    private func refreshFill() {
        var fraction: CGFloat = 1
        if let countdown {
            fraction = min(1, max(0, CGFloat((CACurrentMediaTime() - countdown.start) / countdown.duration)))
        }
        for (index, fill) in fills.enumerated() {
            let width = index == currentPage ? Self.current * fraction : 0
            fill.frame = CGRect(x: 0, y: 0, width: width, height: Self.dot)
        }
    }

    /// Empties the current capsule, fills it over `duration`, then calls `done`.
    func startProgress(duration: TimeInterval, done: @escaping () -> Void) {
        countdown = (CACurrentMediaTime(), duration, done)
        if displayLink == nil {
            let link = CADisplayLink(target: DisplayLinkTarget(self), selector: #selector(DisplayLinkTarget.tick))
            // Common modes, so the countdown keeps going while something scrolls.
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        refreshFill()
    }

    /// Stops counting down and shows the current capsule solid.
    func stopProgress() {
        countdown = nil
        displayLink?.invalidate()
        displayLink = nil
        refreshFill()
    }

    fileprivate func tick() {
        guard let countdown else { return stopProgress() }
        refreshFill()
        guard CACurrentMediaTime() - countdown.start >= countdown.duration else { return }
        // Clear first: `done` usually starts the next countdown.
        self.countdown = nil
        displayLink?.invalidate()
        displayLink = nil
        countdown.done()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopProgress() }
    }

    /// Holds the indicator weakly, so the display link doesn't keep it alive.
    private final class DisplayLinkTarget {
        weak var owner: SlideProgressIndicator?
        init(_ owner: SlideProgressIndicator) { self.owner = owner }
        @objc func tick() { MainActor.assumeIsolated { owner?.tick() } }
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let x = gesture.location(in: self).x
        guard let nearest = tracks.indices.min(by: { abs(tracks[$0].frame.midX - x) < abs(tracks[$1].frame.midX - x) }),
              nearest != currentPage else { return }
        onSelect?(nearest)
    }

    override func accessibilityIncrement() {
        guard numberOfPages > 0 else { return }
        onSelect?((currentPage + 1) % numberOfPages)
    }

    override func accessibilityDecrement() {
        guard numberOfPages > 0 else { return }
        onSelect?((currentPage - 1 + numberOfPages) % numberOfPages)
    }
}

/// Reports the start of any touch without claiming it, so scrolling, taps and
/// the rulers underneath keep working.
private final class TouchDownRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        handler()
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
}

/// Runs delayed steps for a demo; `cancel` drops any that haven't run yet.
@MainActor
private final class DemoClock {
    private var generation = 0

    func cancel() { generation += 1 }

    func after(_ delay: TimeInterval, _ block: @escaping @MainActor () -> Void) {
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == current else { return }
                block()
            }
        }
    }
}

private extension UIFont {
    func withDesign(_ design: UIFontDescriptor.SystemDesign) -> UIFont {
        fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: pointSize) } ?? self
    }
}
