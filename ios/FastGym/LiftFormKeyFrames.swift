import UIKit

// Key frames of a Form check: the same moments the AI review looks at (see
// `FormReviewPanel.choose`), shown as stills under the video, full screen in
// a pager, and handed to Coach with the measurements behind them. Also the
// exercise page's row of saved recordings.

// MARK: - Choosing and describing

enum LiftFormKeyFrames {
    /// The stills Coach gets: the bottom of each rep on the sheet first, where
    /// most faults show, then lockouts, then the rest, kept in time order.
    static func coachPicks(_ panels: [FormReviewPanel], limit: Int = 6) -> [FormReviewPanel] {
        func priority(_ phase: FormReviewPanel.Phase) -> Int {
            switch phase {
            case .bottom: 0
            case .lockout: 1
            case .top: 2
            case .ascent: 3
            case .descent: 4
            }
        }
        let ranked = panels.enumerated().sorted { (priority($0.element.phase), $0.offset) < (priority($1.element.phase), $1.offset) }
        return ranked.prefix(limit).map(\.element).sorted { $0.number < $1.number }
    }

    /// "Here's my Back Squat set from Today, 18:04: 5 reps, flagged: Chest dropped. What should I fix?"
    static func coachDraft(exercise: String, date: Date, summary: LiftFormSummary) -> String {
        let count = summary.reps.count
        let reps = "\(count) " + AppLanguage.countUnit(count, english: ("rep", "reps"), ukrainian: ("повторення", "повторення", "повторень"))
        let flagged = summary.findings.filter { $0.feedback.level > .good }.map(\.feedback.title)
        let when = Calendar.current.isDateInToday(date) ? AppLanguage.text("today") : FormCheckRecord.dateTitle(date)
        return flagged.isEmpty
            ? String(format: AppLanguage.text("Here's my %@ set from %@: %@, nothing flagged. What should I fix?"), exercise, when, reps)
            : String(format: AppLanguage.text("Here's my %@ set from %@: %@, flagged: %@. What should I fix?"), exercise, when, reps, flagged.joined(separator: ", "))
    }

    /// What one still shows, in words Coach can use: it reads text, not pictures.
    static func stillDescription(_ panel: FormReviewPanel, frame: PoseFrame?) -> String {
        var angles: [String] = []
        if let knee = frame?.kneeAngle { angles.append("knee \(Int(knee.rounded()))°") }
        if let hip = frame?.hipAngle { angles.append("hip \(Int(hip.rounded()))°") }
        if let elbow = frame?.elbowAngle { angles.append("elbow \(Int(elbow.rounded()))°") }
        if let lean = frame?.torsoLean { angles.append("torso lean \(Int(lean.rounded()))° from vertical") }
        var text = "Still \(panel.number) (rep \(panel.rep), \(panel.phase.rawValue), at \(String(format: "%.1f", panel.time)) s)."
        text += angles.isEmpty ? " No joint angles could be measured in this frame." : " Tracked angles (180° is straight): " + angles.joined(separator: ", ") + "."
        return text
    }

    /// The set's measurements, and the AI review when there is one, as one attachment's text.
    static func coachMeasurements(json: String, review: StoredFormReview?) -> String {
        var text = "Form check measured on the phone from 2D body tracking. Panel numbers match the attached stills.\n" + json
        if let review = review?.review {
            text += "\n\nEarlier AI review of these stills: " + review.headline
            for cue in review.cues { text += "\n- " + cue.title + ": " + cue.detail }
        }
        return text
    }
}

// MARK: - Strip

/// A collage of lift phases under the report's video. Tap a tile to pause the
/// video there; long-press or the expand button for the full-screen pager.
final class LiftFormKeyFramesView: UIStackView {
    var onSelect: ((Int) -> Void)?
    var onExpand: ((Int) -> Void)?
    private(set) var panels: [FormReviewPanel] = []
    private(set) var images: [UIImage] = []
    private let repControl = UISegmentedControl()
    private let grid = UIStackView()
    private var tiles: [KeyFrameTile] = []
    private var repNumbers: [Int] = []
    private var visibleIndices: [Int] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        spacing = 10

        let title = LiftFormUI.sectionTitle(AppLanguage.text("Lift frames"))
        var expand = UIButton.Configuration.plain()
        expand.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right")
        expand.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .subheadline).applying(UIImage.SymbolConfiguration(weight: .semibold))
        expand.baseForegroundColor = Theme.accent
        expand.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 4)
        let expandButton = UIButton(configuration: expand)
        expandButton.accessibilityLabel = AppLanguage.text("Show key frames full screen")
        expandButton.addAction(UIAction { [weak self] _ in
            guard let self, let first = self.visibleIndices.first else { return }
            self.onExpand?(first)
        }, for: .touchUpInside)
        expandButton.setContentHuggingPriority(.required, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [title, UIView(), expandButton])
        header.alignment = .center
        header.isLayoutMarginsRelativeArrangement = true
        header.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0)
        addArrangedSubview(header)

        repControl.accessibilityLabel = AppLanguage.text("Reps")
        repControl.addAction(UIAction { [weak self] _ in self?.showSelectedRep() }, for: .valueChanged)
        addArrangedSubview(repControl)
        grid.axis = .vertical
        grid.spacing = 10
        addArrangedSubview(grid)
    }

    required init(coder: NSCoder) { fatalError() }

    /// Lays out empty slots for these moments; `setImages` fills them.
    func show(_ panels: [FormReviewPanel]) {
        self.panels = panels
        images = []
        let previousRep = repNumbers.indices.contains(repControl.selectedSegmentIndex) ? repNumbers[repControl.selectedSegmentIndex] : nil
        repNumbers = panels.map(\.rep).reduce(into: []) { reps, number in
            if reps.last != number { reps.append(number) }
        }
        repControl.removeAllSegments()
        for (index, rep) in repNumbers.enumerated() {
            repControl.insertSegment(withTitle: String(format: AppLanguage.text("Rep %d"), rep), at: index, animated: false)
        }
        repControl.selectedSegmentIndex = repNumbers.firstIndex { $0 == previousRep } ?? 0
        repControl.isHidden = repNumbers.count < 2
        showSelectedRep()
        isHidden = panels.isEmpty
    }

    private func showSelectedRep() {
        grid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard repNumbers.indices.contains(repControl.selectedSegmentIndex) else {
            visibleIndices = []
            tiles = []
            return
        }
        let rep = repNumbers[repControl.selectedSegmentIndex]
        visibleIndices = panels.indices.filter { panels[$0].rep == rep }
        tiles = visibleIndices.map { index in
            let panel = panels[index]
            let tile = KeyFrameTile(caption: panel.phaseTitle, accessibilityLabel: panel.label)
            tile.addAction(UIAction { [weak self] _ in self?.onSelect?(index) }, for: .touchUpInside)
            tile.onLongPress = { [weak self] in self?.onExpand?(index) }
            if images.indices.contains(index) { tile.image = images[index] }
            return tile
        }
        let columns = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 2 : 3
        for start in stride(from: 0, to: tiles.count, by: columns) {
            let end = min(start + columns, tiles.count)
            var items: [UIView] = Array(tiles[start..<end])
            items.append(contentsOf: (items.count..<columns).map { _ in
                let spacer = UIView()
                spacer.heightAnchor.constraint(equalToConstant: 0).isActive = true
                return spacer
            })
            let row = UIStackView(arrangedSubviews: items)
            row.alignment = .top
            row.distribution = .fillEqually
            row.spacing = 8
            grid.addArrangedSubview(row)
        }
    }

    /// Fills the slots and brings the stills in one after another.
    func setImages(_ images: [UIImage]) {
        guard images.count == panels.count else { return }
        self.images = images
        for (tile, index) in zip(tiles, visibleIndices) { tile.image = images[index] }
        BlurReveal.stagger(tiles.map(\.imageView), interval: 0.04)
    }
}

/// One still and its "Rep 2 · Bottom" caption.
private final class KeyFrameTile: PressableControl {
    let imageView = UIImageView()
    var onLongPress: (() -> Void)?
    private let spinner = UIActivityIndicatorView(style: .medium)

    var image: UIImage? {
        didSet {
            imageView.image = image
            spinner.stopAnimating()
        }
    }

    init(caption: String, accessibilityLabel: String) {
        super.init(frame: .zero)
        pressedScale = 0.95
        let slot = UIView()
        slot.backgroundColor = .black
        slot.layer.cornerRadius = 14
        slot.layer.cornerCurve = .continuous
        slot.clipsToBounds = true
        slot.isUserInteractionEnabled = false
        imageView.contentMode = .scaleAspectFill
        imageView.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = .white
        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        slot.addSubview(spinner)
        slot.addSubview(imageView)
        slot.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = caption
        label.font = .preferredFont(forTextStyle: .caption1).withWeight(.medium)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 2
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(slot)
        addSubview(label)
        NSLayoutConstraint.activate([
            slot.topAnchor.constraint(equalTo: topAnchor),
            slot.leadingAnchor.constraint(equalTo: leadingAnchor),
            slot.trailingAnchor.constraint(equalTo: trailingAnchor),
            slot.heightAnchor.constraint(equalTo: slot.widthAnchor, multiplier: 1.05),
            imageView.topAnchor.constraint(equalTo: slot.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: slot.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: slot.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: slot.trailingAnchor),
            spinner.centerXAnchor.constraint(equalTo: slot.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: slot.centerYAnchor),
            label.topAnchor.constraint(equalTo: slot.bottomAnchor, constant: 6),
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:))))
        isAccessibilityElement = true
        accessibilityTraits = .button
        self.accessibilityLabel = accessibilityLabel
        accessibilityHint = AppLanguage.text("Shows this moment in the video.")
        accessibilityCustomActions = [UIAccessibilityCustomAction(name: AppLanguage.text("Show full screen")) { [weak self] _ in
            self?.onLongPress?()
            return true
        }]
    }

    required init?(coder: NSCoder) { nil }

    @objc private func longPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onLongPress?()
    }
}

// MARK: - Full screen

/// The key frames full screen: swipe between them, pinch or double-tap to zoom.
final class LiftFormKeyFramesViewController: UIViewController, UIScrollViewDelegate {
    private let images: [UIImage]
    private let captions: [String]
    private var index: Int
    private let pager = UIScrollView()
    private var pages: [ZoomingImageView] = []
    private let caption = UILabel()
    private var laidOutWidth: CGFloat = 0

    init(images: [UIImage], captions: [String], start: Int) {
        self.images = images
        self.captions = captions
        index = min(max(0, start), max(0, images.count - 1))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    /// Wrapped in a dark navigation controller, ready to present.
    static func sheet(images: [UIImage], captions: [String], start: Int) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: LiftFormKeyFramesViewController(images: images, captions: captions, start: start))
        navigation.navigationBar.barStyle = .black
        navigation.overrideUserInterfaceStyle = .dark
        navigation.modalPresentationStyle = .fullScreen
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.delegate = self
        pager.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pager)
        pages = images.map { ZoomingImageView(image: $0) }
        pages.forEach(pager.addSubview)

        caption.font = .preferredFont(forTextStyle: .headline)
        caption.adjustsFontForContentSizeCategory = true
        caption.textColor = .white
        caption.textAlignment = .center
        caption.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(caption)
        NSLayoutConstraint.activate([
            pager.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            pager.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pager.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pager.bottomAnchor.constraint(equalTo: caption.topAnchor, constant: -12),
            caption.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            caption.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            caption.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
        ])
        renderCaption()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = pager.bounds.size
        guard size.width > 0, size.width != laidOutWidth || pages.first?.frame.height != size.height else { return }
        laidOutWidth = size.width
        for (offset, page) in pages.enumerated() {
            page.frame = CGRect(x: CGFloat(offset) * size.width, y: 0, width: size.width, height: size.height)
        }
        pager.contentSize = CGSize(width: size.width * CGFloat(pages.count), height: size.height)
        pager.contentOffset = CGPoint(x: CGFloat(index) * size.width, y: 0)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === pager, pager.bounds.width > 0 else { return }
        let page = min(max(0, Int((pager.contentOffset.x / pager.bounds.width).rounded())), pages.count - 1)
        guard page != index else { return }
        pages[index].resetZoom()
        index = page
        renderCaption()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func renderCaption() {
        title = String(format: AppLanguage.text("%d of %d"), index + 1, images.count)
        caption.text = captions.indices.contains(index) ? captions[index] : nil
        pages.enumerated().forEach { $0.element.accessibilityLabel = captions.indices.contains($0.offset) ? captions[$0.offset] : nil }
    }
}

/// One page of the pager: an image that zooms with a pinch or a double tap.
private final class ZoomingImageView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()

    init(image: UIImage) {
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = 4
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        imageView.image = image
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        isAccessibilityElement = true
        accessibilityTraits = .image
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard zoomScale == 1 else { return }
        imageView.frame = CGRect(origin: .zero, size: bounds.size)
        contentSize = bounds.size
    }

    func resetZoom() { setZoomScale(1, animated: false) }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @objc private func toggleZoom(_ gesture: UITapGestureRecognizer) {
        if zoomScale > 1 {
            setZoomScale(1, animated: true)
        } else {
            let point = gesture.location(in: imageView)
            zoom(to: CGRect(x: point.x - bounds.width / 6, y: point.y - bounds.height / 6, width: bounds.width / 3, height: bounds.height / 3), animated: true)
        }
    }
}

// MARK: - Recordings on an exercise page

extension LiftFormHistory {
    /// Checks shown on an exercise's page: ones saved for it, plus checks left on
    /// "Detect lift" when this is the exercise that lift is reported as.
    func records(forExerciseId id: String, lift: LiftKind, catalog: [CatalogExercise]) -> [FormCheckRecord] {
        let plainest = LiftExercisePicker.plainest(lift, catalog: catalog).id
        return records.filter { record in
            if record.exerciseId == id { return true }
            return record.exerciseId == nil && record.liftKind == lift && plainest == id
        }
    }
}

/// "Recordings": an exercise's saved Form checks as a row of thumbnails, newest
/// first, followed by a thumbnail-sized tile to record or upload a new check
/// for this exercise. Tap a thumbnail to reopen it; "See all" lists every one.
final class FormCheckRecordingsSection: UIStackView {
    private let store: GymStore
    private let exerciseId: String
    private let exerciseName: String
    private let lift: LiftKind
    private weak var host: UIViewController?
    private let scroll = UIScrollView()
    private let row = UIStackView()
    private let seeAll = UIButton(type: .system)
    private let addButton = UIButton(type: .system)
    private let progressCard = LiftFormProgressCard()
    private let flow: LiftFormFlow
    private var observer: NSObjectProtocol?
    private var shownIDs: [UUID] = []
    private var history: LiftFormHistory { LiftFormHistory.current(store) }

    init(store: GymStore, exerciseId: String, exerciseName: String, lift: LiftKind, host: UIViewController) {
        self.store = store
        self.exerciseId = exerciseId
        self.exerciseName = exerciseName
        self.lift = lift
        self.host = host
        self.flow = LiftFormFlow(
            host: host,
            store: store,
            exercise: { LiftFormViewController.Exercise(id: exerciseId, name: exerciseName, lift: lift) }
        )
        super.init(frame: .zero)
        axis = .vertical
        spacing = 10

        let title = UILabel()
        title.text = AppLanguage.text("Recordings")
        title.font = HistoryChartView.rounded(20, .bold)
        title.textColor = .label
        title.accessibilityTraits = .header
        var config = UIButton.Configuration.plain()
        config.contentInsets = .zero
        config.baseForegroundColor = Theme.accent
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
            return attributes
        }
        seeAll.configuration = config
        seeAll.setContentHuggingPriority(.required, for: .horizontal)
        seeAll.addAction(UIAction { [weak self] _ in self?.showAll() }, for: .touchUpInside)

        var addConfig = UIButton.Configuration.glassOrGray()
        addConfig.cornerStyle = .fixed
        addConfig.background.cornerRadius = FormCheckRecordingTile.thumbnailCornerRadius
        addConfig.image = UIImage(systemName: "plus")
        addConfig.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .title2)
            .applying(UIImage.SymbolConfiguration(weight: .semibold))
        addConfig.baseForegroundColor = .label
        addButton.configuration = addConfig
        addButton.accessibilityLabel = AppLanguage.text("Add recording")
        addButton.accessibilityHint = AppLanguage.text("Record a new set or upload a video for this exercise.")
        addButton.showsMenuAsPrimaryAction = true
        addButton.menu = UIMenu(children: [
            UIAction(title: AppLanguage.text("Record set"), image: UIImage(systemName: "video.fill")) { [weak self] _ in
                self?.flow.openCamera()
            },
            UIAction(title: AppLanguage.text("Choose from Photos"), image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
                self?.flow.pickFromPhotos()
            },
            UIAction(title: AppLanguage.text("Choose from Files"), image: UIImage(systemName: "folder")) { [weak self] _ in
                self?.flow.pickFromFiles()
            },
        ])
        NSLayoutConstraint.activate([
            addButton.widthAnchor.constraint(equalToConstant: FormCheckRecordingTile.thumbnailWidth),
            addButton.heightAnchor.constraint(equalToConstant: FormCheckRecordingTile.thumbnailHeight),
        ])

        addArrangedSubview(HomeSectionHeader(title: title, actions: seeAll))

        progressCard.onCancel = { [weak self] in self?.flow.cancelAnalysis() }
        addArrangedSubview(progressCard)
        flow.onStateChange = { [weak self] analyzing, progress, statusText in
            self?.progressCard.update(analyzing: analyzing, progress: progress, statusText: statusText)
            self?.addButton.isEnabled = !analyzing
        }

        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.clipsToBounds = false
        row.axis = .horizontal
        row.spacing = 12
        row.alignment = .top
        row.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            row.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        addArrangedSubview(scroll)

        observer = NotificationCenter.default.addObserver(forName: LiftFormHistory.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.render(animated: true) }
        }
        render(animated: false)
    }

    required init(coder: NSCoder) { fatalError() }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private var records: [FormCheckRecord] {
        history.records(forExerciseId: exerciseId, lift: lift, catalog: store.catalog)
    }

    private func render(animated: Bool) {
        let records = records
        let ids = records.map(\.id)
        let arriving = Set(ids).subtracting(shownIDs)
        shownIDs = ids
        for view in row.arrangedSubviews where view !== addButton {
            view.removeFromSuperview()
        }
        var newTiles: [UIView] = []
        for (index, record) in records.enumerated() {
            let tile = FormCheckRecordingTile(record: record, history: history)
            tile.addAction(UIAction { [weak self] _ in
                guard let self, let record = self.history.record(record.id) else { return }
                self.host?.openFormCheck(record, store: self.store)
            }, for: .touchUpInside)
            row.insertArrangedSubview(tile, at: index)
            if arriving.contains(record.id) { newTiles.append(tile) }
        }
        if addButton.superview !== row {
            row.addArrangedSubview(addButton)
        }
        seeAll.configuration?.title = records.count > 1
            ? String(format: AppLanguage.text("See all %d"), records.count)
            : AppLanguage.text("See all")
        seeAll.isHidden = records.isEmpty
        if animated, window != nil, !newTiles.isEmpty {
            layoutIfNeeded()
            BlurReveal.stagger(newTiles)
        }
    }

    private func showAll() {
        let lift = lift, exerciseId = exerciseId, catalog = store.catalog
        let list = LiftFormHistoryViewController(store: store, title: AppLanguage.text("Recordings")) { history in
            history.records(forExerciseId: exerciseId, lift: lift, catalog: catalog)
        }
        host?.navigationController?.pushViewController(list, animated: true)
    }
}

/// A saved check as a tile: its thumbnail with the worst finding's icon, the date and the result.
private final class FormCheckRecordingTile: PressableControl {
    static let thumbnailWidth: CGFloat = 112
    static let thumbnailHeight: CGFloat = thumbnailWidth * 4 / 3
    static let thumbnailCornerRadius: CGFloat = 16

    init(record: FormCheckRecord, history: LiftFormHistory) {
        super.init(frame: .zero)
        let thumbnail = UIImageView()
        thumbnail.backgroundColor = .black
        thumbnail.contentMode = .scaleAspectFill
        thumbnail.layer.cornerRadius = Self.thumbnailCornerRadius
        thumbnail.layer.cornerCurve = .continuous
        thumbnail.clipsToBounds = true
        if let image = history.thumbnail(record) {
            thumbnail.image = image
        } else {
            thumbnail.image = UIImage(systemName: "figure.strengthtraining.traditional")
            thumbnail.tintColor = .white.withAlphaComponent(0.5)
            thumbnail.contentMode = .center
        }
        thumbnail.translatesAutoresizingMaskIntoConstraints = false

        let badge = FormCheckRowStyle.levelIcon(record)
        badge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline).applying(UIImage.SymbolConfiguration(weight: .semibold))
        badge.layer.shadowColor = UIColor.black.cgColor
        badge.layer.shadowOpacity = 0.35
        badge.layer.shadowRadius = 3
        badge.layer.shadowOffset = .zero
        badge.translatesAutoresizingMaskIntoConstraints = false
        thumbnail.addSubview(badge)

        if record.source != .camera {
            let source = UIImageView(image: UIImage(systemName: "video.fill"))
            source.tintColor = .white
            source.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            source.layer.shadowColor = UIColor.black.cgColor
            source.layer.shadowOpacity = 0.4
            source.layer.shadowRadius = 2
            source.layer.shadowOffset = .zero
            source.translatesAutoresizingMaskIntoConstraints = false
            thumbnail.addSubview(source)
            NSLayoutConstraint.activate([
                source.leadingAnchor.constraint(equalTo: thumbnail.leadingAnchor, constant: 8),
                source.bottomAnchor.constraint(equalTo: thumbnail.bottomAnchor, constant: -8),
            ])
        }

        let date = UILabel()
        date.text = record.dateTitle
        date.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
        date.adjustsFontForContentSizeCategory = true
        date.numberOfLines = 2
        let result = UILabel()
        result.text = history.savingClips.contains(record.id) ? AppLanguage.text("Saving clip…") : record.resultLine
        result.font = .preferredFont(forTextStyle: .caption1)
        result.adjustsFontForContentSizeCategory = true
        result.textColor = .secondaryLabel
        result.numberOfLines = 2
        let text = UIStackView(arrangedSubviews: [date, result])
        text.axis = .vertical
        text.spacing = 1
        text.translatesAutoresizingMaskIntoConstraints = false
        text.isUserInteractionEnabled = false
        thumbnail.isUserInteractionEnabled = false
        addSubview(thumbnail)
        addSubview(text)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.thumbnailWidth),
            thumbnail.topAnchor.constraint(equalTo: topAnchor),
            thumbnail.leadingAnchor.constraint(equalTo: leadingAnchor),
            thumbnail.trailingAnchor.constraint(equalTo: trailingAnchor),
            thumbnail.heightAnchor.constraint(equalToConstant: Self.thumbnailHeight),
            badge.topAnchor.constraint(equalTo: thumbnail.topAnchor, constant: 7),
            badge.trailingAnchor.constraint(equalTo: thumbnail.trailingAnchor, constant: -7),
            text.topAnchor.constraint(equalTo: thumbnail.bottomAnchor, constant: 7),
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            text.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = [record.dateTitle, record.resultLine].joined(separator: ", ")
        accessibilityHint = AppLanguage.text("Opens this check.")
    }

    required init?(coder: NSCoder) { nil }
}
