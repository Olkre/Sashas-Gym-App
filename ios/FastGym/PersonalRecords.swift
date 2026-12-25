import UIKit

/// SGym's personal-record rules (`PersonalRecordPolicy` and
/// `WorkoutRowsRulerRecords`): a strength set is a record when its weight
/// beats every earlier session, or its reps beat the best reps earlier
/// sessions managed at that weight.
struct PersonalRecords {
    enum Feedback: Equatable { case none, celebrate, update }

    struct Result: Equatable {
        var feedback: Feedback
        var title: String
        var message: String
    }

    /// Per set: whether it already holds a weight or reps record, so a
    /// record is celebrated once when crossed and later edits only update it.
    private struct State {
        var weightRecord = false
        var repsRecord = false
        var previousWeight: Double?
    }

    private var bestWeight: Double?
    private var performances: [(weight: Double, reps: Int)] = []
    private var states: [String: State] = [:]

    /// Earlier sessions only; the live workout isn't part of the benchmark.
    init(history: [HistorySession]) {
        performances = history.flatMap(\.sets).compactMap { set in
            guard set.kind == "strength", set.weight > 0, set.reps > 0 else { return nil }
            return (set.weight, Int(set.reps.rounded()))
        }
        bestWeight = performances.map(\.weight).max()
    }

    var hasBenchmark: Bool { bestWeight != nil }

    /// Records the set's new values and says whether to celebrate.
    mutating func evaluate(setId: String, weight: Double, reps: Int) -> Result? {
        guard let bestWeight, weight > 0, reps > 0 else {
            states[setId] = nil
            return nil
        }
        let bestReps = Self.bestReps(at: weight, performances: performances)
        var state = states[setId] ?? State()
        let newWeight = weight > bestWeight
        let newReps = bestReps.map { reps > $0 } ?? false
        let crossesWeight = newWeight && !state.weightRecord
        let crossesReps = newReps && (!state.repsRecord || state.previousWeight != weight)
        state.weightRecord = newWeight
        state.repsRecord = newReps
        state.previousWeight = weight
        states[setId] = state

        let feedback: Feedback = crossesWeight || crossesReps ? .celebrate : (newWeight || newReps ? .update : .none)
        guard feedback != .none else { return Result(feedback: .none, title: "", message: "") }
        var values: [String] = []
        var previous: [String] = []
        if newWeight {
            values.append("\(WeightUnit.text(weight))")
            previous.append("\(WeightUnit.text(bestWeight))")
        }
        if newReps, let bestReps {
            values.append("\(reps) reps")
            previous.append("\(bestReps) reps")
        }
        return Result(
            feedback: feedback,
            title: "You beat your PR!",
            message: "\(values.joined(separator: " / ")) · Previous best: \(previous.joined(separator: " / "))"
        )
    }

    /// Whether the set's last evaluated values beat earlier sessions.
    func isRecord(_ setId: String) -> Bool {
        guard let state = states[setId] else { return false }
        return state.weightRecord || state.repsRecord
    }

    mutating func forget(_ setId: String) {
        states[setId] = nil
    }

    /// SGym's `HistoricalSet.bestReps(at:)`: the best reps at this weight,
    /// counting heavier weights and interpolating between neighbors.
    static func bestReps(at target: Double, performances: [(weight: Double, reps: Int)]) -> Int? {
        guard target > 0 else { return nil }
        var byWeight: [Double: Int] = [:]
        for performance in performances where performance.weight > 0 && performance.reps > 0 {
            if let key = byWeight.keys.first(where: { abs($0 - performance.weight) < 0.001 }) {
                byWeight[key] = max(byWeight[key] ?? 0, performance.reps)
            } else {
                byWeight[performance.weight] = performance.reps
            }
        }
        guard !byWeight.isEmpty else { return nil }
        var candidates: [Int] = []
        if let exact = byWeight.first(where: { abs($0.key - target) < 0.001 })?.value {
            candidates.append(exact)
        }
        if let heavier = byWeight.filter({ $0.key > target + 0.001 }).map(\.value).max() {
            candidates.append(heavier)
        }
        let lighter = byWeight.keys.filter { $0 < target - 0.001 }.max()
        let heavier = byWeight.keys.filter { $0 > target + 0.001 }.min()
        if let lighter, let heavier, let low = byWeight[lighter], let high = byWeight[heavier], heavier > lighter {
            let progress = (target - lighter) / (heavier - lighter)
            candidates.append(max(1, Int((Double(low) + progress * Double(high - low)).rounded())))
        }
        return candidates.max()
    }
}

/// SGym's personal-record toast: a trophy, "You beat your PR!" and the
/// previous best, sliding down from the top of the screen.
final class PersonalRecordToast: UIView {
    private static weak var current: PersonalRecordToast?

    private let glass: UIVisualEffectView
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private var hideWork: DispatchWorkItem?

    private init() {
        if #available(iOS 26.0, *) {
            glass = UIVisualEffectView(effect: UIGlassEffect())
            glass.cornerConfiguration = .uniformCorners(radius: .fixed(28))
        } else {
            glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
            glass.layer.cornerRadius = 28
            glass.layer.cornerCurve = .continuous
            glass.clipsToBounds = true
        }
        super.init(frame: .zero)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)

        let trophy = UIImageView(image: UIImage(systemName: "trophy.fill"))
        trophy.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)
        trophy.tintColor = HistoryChartView.recordTint
        trophy.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.font = HistoryChartView.rounded(17, .bold)
        titleLabel.textColor = .label
        messageLabel.font = HistoryChartView.rounded(14, .medium)
        messageLabel.textColor = .secondaryLabel
        messageLabel.numberOfLines = 2
        let text = UIStackView(arrangedSubviews: [titleLabel, messageLabel])
        text.axis = .vertical
        text.spacing = 2
        let row = UIStackView(arrangedSubviews: [trophy, text])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 14
        row.translatesAutoresizingMaskIntoConstraints = false
        glass.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: 14),
            row.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -14),
            row.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 20),
            row.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -20),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissNow))
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Celebrates a new record. Only one toast shows at a time.
    static func show(title: String, message: String, in window: UIWindow?) {
        guard let window else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let toast = current ?? PersonalRecordToast()
        let isNew = toast.superview == nil
        toast.set(title: title, message: message)
        if isNew {
            toast.translatesAutoresizingMaskIntoConstraints = false
            window.addSubview(toast)
            NSLayoutConstraint.activate([
                toast.topAnchor.constraint(equalTo: window.safeAreaLayoutGuide.topAnchor, constant: 6),
                toast.leadingAnchor.constraint(equalTo: window.leadingAnchor, constant: 16),
                toast.trailingAnchor.constraint(equalTo: window.trailingAnchor, constant: -16),
            ])
            current = toast
            window.layoutIfNeeded()
            let reduce = UIAccessibility.isReduceMotionEnabled
            toast.alpha = 0
            toast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: -24).scaledBy(x: 0.92, y: 0.92)
            UIView.animate(springDuration: reduce ? 0.2 : 0.45, bounce: reduce ? 0 : 0.25) {
                toast.alpha = 1
                toast.transform = .identity
            }
        }
        UIAccessibility.post(notification: .announcement, argument: "\(title). \(message)")
        toast.scheduleHide()
    }

    /// Edits within a record already celebrated refresh the open toast.
    static func update(title: String, message: String) {
        guard let current else { return }
        current.set(title: title, message: message)
        current.scheduleHide()
    }

    private func set(title: String, message: String) {
        titleLabel.text = title
        messageLabel.text = message
        accessibilityLabel = "\(title). \(message)"
    }

    private func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismissNow() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: work)
    }

    @objc private func dismissNow() {
        hideWork?.cancel()
        let reduce = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .curveEaseIn]) {
            self.alpha = 0
            if !reduce { self.transform = CGAffineTransform(translationX: 0, y: -16).scaledBy(x: 0.95, y: 0.95) }
        } completion: { _ in
            self.removeFromSuperview()
            if Self.current === self { Self.current = nil }
        }
    }
}
