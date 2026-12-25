import UIKit

/// Big-three total over time: a stepped line of running bests with the club
/// goal dashed across it. Tap or drag sideways to inspect a step.
final class ThousandClubChartView: UIView, UIGestureRecognizerDelegate {
    private var points: [ThousandClubHistoryPoint] = []
    private var goalLb: Double = 1000
    private var liftTitles: [String] = []
    private var selectedIndex: Int?

    private let valueLabel = UILabel()
    private let captionLabel = UILabel()
    private let emptyLabel = UILabel()
    private let plot = UIView()
    private let fill = CAGradientLayer()
    private let fillMask = CAShapeLayer()
    private let line = CAShapeLayer()
    private let goalLine = CAShapeLayer()
    private let goalLabel = UILabel()
    private let marker = CAShapeLayer()
    private let markerRule = CAShapeLayer()
    private let startLabel = UILabel()
    private let endLabel = UILabel()

    static let plotHeight: CGFloat = 160

    override init(frame: CGRect) {
        super.init(frame: frame)
        valueLabel.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .rounded(24, .bold), maximumPointSize: 32)
        valueLabel.adjustsFontForContentSizeCategory = true
        captionLabel.font = .preferredFont(forTextStyle: .footnote)
        captionLabel.adjustsFontForContentSizeCategory = true
        captionLabel.textColor = .secondaryLabel
        captionLabel.numberOfLines = 0
        emptyLabel.font = .preferredFont(forTextStyle: .footnote)
        emptyLabel.adjustsFontForContentSizeCategory = true
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        for label in [goalLabel, startLabel, endLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabel
        }

        line.fillColor = nil
        line.lineWidth = 3
        line.lineJoin = .round
        line.lineCap = .round
        goalLine.fillColor = nil
        goalLine.lineWidth = 1.5
        goalLine.lineDashPattern = [4, 4]
        markerRule.lineWidth = 1
        markerRule.fillColor = nil
        marker.lineWidth = 3
        fill.mask = fillMask
        fill.startPoint = CGPoint(x: 0.5, y: 0)
        fill.endPoint = CGPoint(x: 0.5, y: 1)
        [goalLine, fill, line, markerRule, marker].forEach(plot.layer.addSublayer)
        [goalLabel, startLabel, endLabel, emptyLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            plot.addSubview($0)
        }

        let header = UIStackView(arrangedSubviews: [valueLabel, captionLabel])
        header.axis = .vertical
        header.spacing = 2
        let stack = UIStackView(arrangedSubviews: [header, plot])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            plot.heightAnchor.constraint(equalToConstant: Self.plotHeight + 20),
            startLabel.leadingAnchor.constraint(equalTo: plot.leadingAnchor),
            startLabel.bottomAnchor.constraint(equalTo: plot.bottomAnchor),
            endLabel.trailingAnchor.constraint(equalTo: plot.trailingAnchor),
            endLabel.bottomAnchor.constraint(equalTo: plot.bottomAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: plot.centerYAnchor, constant: -10),
            emptyLabel.leadingAnchor.constraint(equalTo: plot.leadingAnchor, constant: 16),
            emptyLabel.trailingAnchor.constraint(equalTo: plot.trailingAnchor, constant: -16),
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(scrub(_:)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(scrub(_:)))
        pan.delegate = self
        plot.addGestureRecognizer(tap)
        plot.addGestureRecognizer(pan)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: ThousandClubChartView, _) in
            view.applyColors()
        }
        applyColors()
    }

    required init?(coder: NSCoder) { nil }

    func configure(points: [ThousandClubHistoryPoint], goalLb: Double, liftTitles: [String], loading: Bool) {
        let points = points.filter { ThousandClub.isValidDate($0.date) && ThousandClub.validAmount($0.totalLb) != nil }
        if points != self.points { selectedIndex = nil }
        self.points = points
        self.goalLb = ThousandClub.validAmount(goalLb) ?? 1000
        self.liftTitles = liftTitles
        let empty = points.isEmpty
        emptyLabel.isHidden = !empty
        emptyLabel.text = loading
            ? "Loading your history…"
            : "Log squat, bench, and deadlift to start your total."
        [line, fill, goalLine, marker, markerRule].forEach { $0.isHidden = empty }
        [goalLabel, startLabel, endLabel].forEach { $0.isHidden = empty }
        updateHeader()
        setNeedsLayout()
    }

    // MARK: Layout

    private var xRange: (Date, Date) {
        let first = points.first?.date ?? Date()
        let end = max(Date(), points.last?.date ?? Date())
        return end.timeIntervalSince(first) < 86_400 ? (first.addingTimeInterval(-86_400), end) : (first, end)
    }

    private var yRange: (Double, Double) {
        let totals = points.map(\.totalLb)
        let low = totals.min() ?? 0, high = totals.max() ?? goalLb
        // Show the goal when it's within reach of the scale; otherwise it flattens the line.
        let top = goalLb <= high * 1.9 ? max(high, goalLb) : high
        let span = max(top - low, 50)
        return (max(0, low - span * 0.25), top + span * 0.08)
    }

    private func x(for date: Date, in range: (Date, Date)) -> CGFloat {
        let (start, end) = range
        let inset: CGFloat = 6
        let width = max(0, plot.bounds.width - inset * 2)
        let t = end.timeIntervalSince(start) > 0 ? date.timeIntervalSince(start) / end.timeIntervalSince(start) : 1
        return inset + width * CGFloat(min(max(t, 0), 1))
    }

    private func y(for value: Double, in range: (Double, Double)) -> CGFloat {
        let (low, high) = range
        let t = high > low ? (value - low) / (high - low) : 0.5
        return Self.plotHeight * (1 - CGFloat(t)) + 4
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        drawChart()
    }

    private func drawChart() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        fill.frame = plot.bounds
        fillMask.frame = plot.bounds
        guard let first = points.first, plot.bounds.width > 0 else { return }
        let dates = xRange
        let totals = yRange
        func position(_ point: ThousandClubHistoryPoint) -> CGPoint {
            CGPoint(x: x(for: point.date, in: dates), y: y(for: point.totalLb, in: totals))
        }

        // Stepped: a running best holds until the next PR.
        let path = UIBezierPath()
        let start = position(first)
        var last = start
        path.move(to: last)
        for point in points.dropFirst() {
            let next = position(point)
            path.addLine(to: CGPoint(x: next.x, y: last.y))
            path.addLine(to: next)
            last = next
        }
        let endX = x(for: dates.1, in: dates)
        path.addLine(to: CGPoint(x: endX, y: last.y))
        line.path = path.cgPath

        let area = UIBezierPath(cgPath: path.cgPath)
        let bottom = Self.plotHeight + 4
        area.addLine(to: CGPoint(x: endX, y: bottom))
        area.addLine(to: CGPoint(x: start.x, y: bottom))
        area.close()
        fillMask.path = area.cgPath

        let goalY = y(for: goalLb, in: totals)
        let showGoal = goalY >= 0 && goalY <= bottom
        goalLine.isHidden = !showGoal
        goalLabel.isHidden = !showGoal
        if showGoal {
            let goalPath = UIBezierPath()
            goalPath.move(to: CGPoint(x: 0, y: goalY))
            goalPath.addLine(to: CGPoint(x: plot.bounds.width, y: goalY))
            goalLine.path = goalPath.cgPath
            goalLabel.text = "\(WeightUnit.value(goalLb)) \(WeightUnit.current.rawValue)"
            goalLabel.sizeToFit()
            goalLabel.frame.origin = CGPoint(x: 2, y: goalY - goalLabel.bounds.height - 3)
        }

        startLabel.text = HistoryChartView.shortDate.string(from: first.date)
        endLabel.text = "Today"

        let selected = selectedPoint
        let markerPoint = selected.map(position) ?? last
        let dot = UIBezierPath(arcCenter: markerPoint, radius: 5.5, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
        marker.path = dot.cgPath
        if selected != nil {
            let rule = UIBezierPath()
            rule.move(to: CGPoint(x: markerPoint.x, y: 0))
            rule.addLine(to: CGPoint(x: markerPoint.x, y: bottom))
            markerRule.path = rule.cgPath
            markerRule.isHidden = false
        } else {
            markerRule.isHidden = true
        }
    }

    private func applyColors() {
        let accent = Theme.accent.resolvedColor(with: traitCollection)
        line.strokeColor = accent.cgColor
        fill.colors = [accent.withAlphaComponent(0.28).cgColor, accent.withAlphaComponent(0.02).cgColor]
        goalLine.strokeColor = UIColor.secondaryLabel.resolvedColor(with: traitCollection).withAlphaComponent(0.6).cgColor
        markerRule.strokeColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
        marker.strokeColor = accent.cgColor
        marker.fillColor = UIColor.secondarySystemGroupedBackground.resolvedColor(with: traitCollection).cgColor
    }

    // MARK: Header

    private var selectedPoint: ThousandClubHistoryPoint? {
        guard let selectedIndex, points.indices.contains(selectedIndex) else { return nil }
        return points[selectedIndex]
    }

    private func updateHeader() {
        let unit = WeightUnit.current.rawValue
        guard let first = points.first, let latest = points.last else {
            valueLabel.text = "—"
            captionLabel.text = "Your running best for each lift, added up."
            return
        }
        if let point = selectedPoint {
            valueLabel.text = "\(WeightUnit.value(point.totalLb)) \(unit)"
            let lifts = breakdown(point)
            let date = point.date.formatted(date: .abbreviated, time: .omitted)
            captionLabel.text = lifts.isEmpty ? date : "\(date)\n\(lifts)"
        } else {
            valueLabel.text = "\(WeightUnit.value(latest.totalLb)) \(unit)"
            let gain = latest.totalLb - first.totalLb
            let since = Calendar.current.isDate(first.date, equalTo: Date(), toGranularity: .year)
                ? first.date.formatted(.dateTime.month(.abbreviated).day())
                : first.date.formatted(.dateTime.month(.abbreviated).year())
            let summary = points.count > 1 && gain > 0.05
                ? "+\(WeightUnit.text(gain)) since \(since) · \(points.count - 1) PR\(points.count == 2 ? "" : "s")"
                : "Since \(since)"
            // Always two lines, so inspecting a step never changes the cell height.
            let lifts = breakdown(latest)
            captionLabel.text = lifts.isEmpty ? summary : "\(summary)\n\(lifts)"
        }
    }

    private func breakdown(_ point: ThousandClubHistoryPoint) -> String {
        zip(liftTitles, point.liftsLb)
            .map { "\($0) \(WeightUnit.value($1))" }
            .joined(separator: " · ")
    }

    // MARK: Scrubbing

    @objc private func scrub(_ gesture: UIGestureRecognizer) {
        guard !points.isEmpty else { return }
        let location = gesture.location(in: plot)
        let dates = xRange
        // Nearest step at or before the finger: that's the total in effect there.
        let index = points.lastIndex(where: { x(for: $0.date, in: dates) <= location.x + 8 }) ?? 0
        if gesture is UITapGestureRecognizer, index == selectedIndex {
            selectedIndex = nil
        } else if index != selectedIndex {
            selectedIndex = index
            UISelectionFeedbackGenerator().selectionChanged()
        }
        updateHeader()
        drawChart()
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: plot)
        return abs(velocity.x) > abs(velocity.y)
    }
}

final class ThousandClubChartCell: UITableViewCell {
    let chart = ThousandClubChartView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .secondarySystemGroupedBackground
        chart.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(chart)
        NSLayoutConstraint.activate([
            chart.topAnchor.constraint(equalTo: contentView.layoutMarginsGuide.topAnchor, constant: 6),
            chart.bottomAnchor.constraint(equalTo: contentView.layoutMarginsGuide.bottomAnchor, constant: -2),
            chart.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            chart.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }
}
