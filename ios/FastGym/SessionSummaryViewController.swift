import UIKit

/// SGym's post-workout `SessionSummaryView`: "Nice work.", duration,
/// exercises, sets and volume, a body map of this session, muscle
/// categories and any personal records.
struct SessionSummary {
    var title: String
    var duration: TimeInterval
    var exerciseCount: Int
    var setCount: Int
    var volume: Double
    var usage: [MuscleUsage]
    var categoryCounts: [(name: String, sets: Int)]
    var personalRecordNames: [String]

    init(session: WorkoutSession, catalog: [CatalogExercise], personalRecordNames: [String], endedAt: Date = Date()) {
        let worked = session.exercises.filter { !$0.loggedSets.isEmpty }
        title = worked.isEmpty ? AppLanguage.text("Workout complete") : worked.prefix(2).map(\.name).joined(separator: " + ")
        duration = max(0, endedAt.timeIntervalSince1970 - session.startedAt / 1000)
        exerciseCount = worked.count
        setCount = worked.reduce(0) { $0 + $1.loggedSets.count }
        volume = worked.flatMap(\.loggedSets).reduce(0) { total, set in
            set.metrics.kind == "strength" ? total + set.metrics.weightLb * set.metrics.reps : total
        }
        usage = WeeklyProgress.sessionUsage(session: session, catalog: catalog)
        categoryCounts = WeeklyProgress.sessionSetCounts(session: session, catalog: catalog)
            .map { key, sets in (MuscleGroup.allCases.first { $0.rawValue.lowercased() == key }?.rawValue ?? key.capitalized, sets) }
            .sorted { $0.sets != $1.sets ? $0.sets > $1.sets : $0.name < $1.name }
        let workedNames = Set(worked.map(\.name))
        self.personalRecordNames = personalRecordNames.filter { workedNames.contains($0) }
    }

    var durationText: String {
        let minutes = max(0, Int(duration / 60))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    var volumeText: String {
        let displayed = WeightUnit.current.display(pounds: volume)
        return displayed >= 1000 ? String(format: "%.1fk", displayed / 1000) : String(format: "%.0f", displayed)
    }
}

final class SessionSummaryViewController: UIViewController {
    private let summary: SessionSummary

    init(summary: SessionSummary) {
        self.summary = summary
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    static func sheet(summary: SessionSummary) -> UIViewController {
        let navigation = UINavigationController(rootViewController: SessionSummaryViewController(summary: summary))
        navigation.modalPresentationStyle = .pageSheet
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.showsVerticalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])

        stack.addArrangedSubview(header())
        if !summary.usage.isEmpty { stack.addArrangedSubview(bodyMap()) }
        stack.addArrangedSubview(metrics())
        if !summary.categoryCounts.isEmpty { stack.addArrangedSubview(categories()) }
        if !summary.personalRecordNames.isEmpty {
            stack.addArrangedSubview(insight(
                symbol: "trophy.fill",
                tint: UIColor(red: 0.95, green: 0.58, blue: 0.18, alpha: 1),
                title: summary.personalRecordNames.count == 1 ? AppLanguage.text("New personal best") : AppLanguage.text("Personal bests"),
                message: summary.personalRecordNames.joined(separator: ", ")
            ))
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIAccessibility.post(notification: .screenChanged, argument: "Nice work. \(summary.title)")
    }

    // MARK: - Pieces

    private func header() -> UIView {
        let badge = UIView()
        badge.backgroundColor = UIColor(red: 0.77, green: 0.91, blue: 0.84, alpha: 1)
        badge.layer.cornerRadius = 34
        let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .bold)))
        check.tintColor = UIColor(red: 0.16, green: 0.45, blue: 0.34, alpha: 1)
        check.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(check)
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 68),
            badge.heightAnchor.constraint(equalToConstant: 68),
            check.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            check.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
        ])
        badge.isAccessibilityElement = false

        let title = UILabel()
        title.text = AppLanguage.text("Nice work.")
        title.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .rounded(34, .bold))
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.textColor = .label
        title.accessibilityTraits = .header
        let subtitle = UILabel()
        subtitle.text = summary.title
        subtitle.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .rounded(17, .semibold))
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.textColor = .secondaryLabel
        subtitle.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [badge, title, subtitle])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(12, after: badge)
        return stack
    }

    private func bodyMap() -> UIView {
        let title = sectionTitle(AppLanguage.text("Muscles trained"))
        let canvas = BodyMapCanvasView()
        canvas.regions = WeeklyProgress.regions(from: summary.usage)
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = AppLanguage.text("Body map of muscles trained this session")
        let card = surface(canvas, padding: 10)
        canvas.heightAnchor.constraint(equalToConstant: 250).isActive = true
        let stack = UIStackView(arrangedSubviews: [title, card])
        stack.axis = .vertical
        stack.spacing = 10
        return stack
    }

    private func metrics() -> UIView {
        let tiles = [
            metric("clock.fill", value: summary.durationText, label: AppLanguage.text("Duration"), tint: .systemBlue),
            metric("figure.strengthtraining.traditional", value: "\(summary.exerciseCount)", label: AppLanguage.text("Exercises"), tint: .systemOrange),
            metric("square.stack.3d.up.fill", value: "\(summary.setCount)", label: AppLanguage.text("Sets"), tint: .systemPurple),
            metric("scalemass.fill", value: "\(summary.volumeText) \(WeightUnit.current.rawValue)", label: AppLanguage.text("Volume"), tint: .systemGreen),
        ]
        func row(_ views: [UIView]) -> UIStackView {
            let row = UIStackView(arrangedSubviews: views)
            configureMetricRow(row)
            row.spacing = 12
            return row
        }
        let grid = UIStackView(arrangedSubviews: [row(Array(tiles[0..<2])), row(Array(tiles[2..<4]))])
        grid.axis = .vertical
        grid.spacing = 12
        return grid
    }

    private func metric(_ symbol: String, value: String, label: String, tint: UIColor) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)))
        icon.tintColor = tint
        icon.contentMode = .left
        let valueLabel = UILabel()
        valueLabel.text = value
        valueLabel.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .rounded(25, .bold))
        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.textColor = .label
        valueLabel.numberOfLines = 0
        let caption = UILabel()
        caption.text = label
        caption.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .rounded(13, .medium))
        caption.adjustsFontForContentSizeCategory = true
        caption.textColor = .secondaryLabel
        caption.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [icon, valueLabel, caption])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(4, after: valueLabel)
        let card = surface(stack, padding: 16)
        card.isAccessibilityElement = true
        card.accessibilityLabel = "\(label), \(value)"
        return card
    }

    private func categories() -> UIView {
        let title = sectionTitle(AppLanguage.text("Muscle categories"))
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 12
        var pending: [UIView] = []
        func flush() {
            let spacer = pending.count == 1 ? UIView() : nil
            if let spacer { pending.append(spacer) }
            let row = UIStackView(arrangedSubviews: pending)
            configureMetricRow(row, spacer: spacer)
            row.spacing = 12
            grid.addArrangedSubview(row)
            pending = []
        }
        for category in summary.categoryCounts {
            let count = UILabel()
            count.text = "\(category.sets)"
            count.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .rounded(20, .bold))
            count.adjustsFontForContentSizeCategory = true
            count.textColor = Theme.accent
            count.setContentHuggingPriority(.required, for: .horizontal)
            count.widthAnchor.constraint(greaterThanOrEqualToConstant: 28).isActive = true
            let name = UILabel()
            name.text = category.name
            name.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .rounded(14, .semibold))
            name.adjustsFontForContentSizeCategory = true
            name.textColor = .label
            name.numberOfLines = 0
            let item = UIStackView(arrangedSubviews: [count, name])
            item.axis = .horizontal
            item.alignment = .firstBaseline
            item.spacing = 10
            item.isAccessibilityElement = true
            item.accessibilityLabel = "\(category.name), \(category.sets) \(category.sets == 1 ? "set" : "sets")"
            pending.append(item)
            if pending.count == 2 { flush() }
        }
        if !pending.isEmpty { flush() }
        let stack = UIStackView(arrangedSubviews: [title, grid])
        stack.axis = .vertical
        stack.spacing = 14
        return surface(stack, padding: 18)
    }

    private func insight(symbol: String, tint: UIColor, title: String, message: String) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .bold)))
        icon.tintColor = tint
        icon.contentMode = .center
        icon.backgroundColor = tint.withAlphaComponent(0.14)
        icon.layer.cornerRadius = 17
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 34),
            icon.heightAnchor.constraint(equalToConstant: 34),
        ])
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .rounded(16, .bold))
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 0
        let messageLabel = UILabel()
        messageLabel.text = message
        messageLabel.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .rounded(14, .medium))
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.textColor = .secondaryLabel
        messageLabel.numberOfLines = 0
        let text = UIStackView(arrangedSubviews: [titleLabel, messageLabel])
        text.axis = .vertical
        text.spacing = 4
        let row = UIStackView(arrangedSubviews: [icon, text])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 13
        let card = surface(row, padding: 16)
        card.isAccessibilityElement = true
        card.accessibilityLabel = "\(title). \(message)"
        return card
    }

    private func configureMetricRow(_ row: UIStackView, spacer: UIView? = nil) {
        let update: (UITraitCollection) -> Void = { [weak row, weak spacer] traits in
            let stacked = traits.preferredContentSizeCategory.isAccessibilityCategory
            row?.axis = stacked ? .vertical : .horizontal
            row?.distribution = stacked ? .fill : .fillEqually
            spacer?.isHidden = stacked
        }
        update(traitCollection)
        row.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: UIStackView, _) in
            update(row.traitCollection)
        }
    }

    private func sectionTitle(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .rounded(19, .bold))
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.accessibilityTraits = .header
        label.numberOfLines = 0
        return label
    }

    private func surface(_ content: UIView, padding: CGFloat) -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: padding),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -padding),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: padding),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -padding),
        ])
        return card
    }
}
