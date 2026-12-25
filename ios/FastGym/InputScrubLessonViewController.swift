import UIKit

enum InputScrubLesson {
    private static let familiarityKey = "FastGymInputScrubFamiliar"

    static func shouldOffer(defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: familiarityKey)
    }

    static func markFamiliar(defaults: UserDefaults = .standard) {
        guard shouldOffer(defaults: defaults) else { return }
        defaults.set(true, forKey: familiarityKey)
    }
}

final class InputScrubLessonViewController: UIViewController {
    private enum Step {
        case light, larger

        var title: String {
            switch self {
            case .light: "Make a small adjustment"
            case .larger: "Switch to larger steps"
            }
        }

        var instruction: String {
            switch self {
            case .light: "Drag the weight a short distance sideways. Right adds weight and left subtracts. The same gesture works on reps."
            case .larger: "Hold the weight until the ruler appears. Slide down for bigger steps or up for smaller ones, then move sideways to change the weight."
            }
        }
    }

    private let kind: SetValueScrub.Kind = WeightUnit.current == .kilograms ? .kilograms : .pounds
    private var weight: Double { didSet { showWeight() } }
    private var step = Step.light
    private var practiced = false
    private var scrubber: SetValueScrubber?
    private let heading = UILabel()
    private let instruction = UILabel()
    private let weightLabel = UILabel()
    private let nextButton = UIButton(type: .system)
    private let practiceStatus = UILabel()
    private let downArrow = UIImageView(image: UIImage(systemName: "arrow.down"))
    private let pill = UIView()

    init() {
        weight = WeightUnit.current == .kilograms ? 60 : 135
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        navigationItem.title = AppLanguage.text("Input scrubbing")
        navigationItem.largeTitleDisplayMode = .never
        let close = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        close.accessibilityLabel = AppLanguage.text("Close")
        navigationItem.leftBarButtonItem = close

        let scroll = UIScrollView()
        let content = UIStackView(arrangedSubviews: [heading, instruction, makePracticeArea(), practiceStatus, nextButton])
        content.axis = .vertical
        content.spacing = 16
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(content)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 24),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -24),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
        ])

        style(heading, as: .title1)
        heading.accessibilityTraits.insert(.header)
        style(instruction, as: .body, color: .secondaryLabel)
        style(practiceStatus, as: .subheadline, color: .secondaryLabel)
        practiceStatus.textAlignment = .center
        nextButton.tintColor = Theme.sgymAccent
        nextButton.addAction(UIAction { [weak self] _ in self?.advance() }, for: .touchUpInside)
        updateStep()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        InputScrubLesson.markFamiliar()
    }

    private func makePracticeArea() -> UIView {
        let area = UIView()
        area.backgroundColor = Theme.setCardBackground
        area.layer.cornerRadius = 24
        area.layer.cornerCurve = .continuous

        let caption = UILabel()
        style(caption, as: .subheadline, color: .secondaryLabel)
        caption.textAlignment = .center
        caption.text = AppLanguage.text("Practice weight")
        caption.isAccessibilityElement = false

        pill.backgroundColor = Theme.sgymAccent.withAlphaComponent(0.1)
        pill.layer.cornerRadius = 12
        pill.layer.cornerCurve = .continuous
        pill.isAccessibilityElement = true
        pill.accessibilityLabel = caption.text
        pill.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: AppLanguage.text("Decrease weight")) { [weak self] _ in
                self?.adjustPracticeWeight(up: false) ?? false
            },
            UIAccessibilityCustomAction(name: AppLanguage.text("Increase weight")) { [weak self] _ in
                self?.adjustPracticeWeight(up: true) ?? false
            },
        ]

        style(weightLabel, as: .title2, color: Theme.sgymAccent)
        weightLabel.textAlignment = .center
        weightLabel.isAccessibilityElement = false

        let sideways = UIImageView(image: UIImage(systemName: "arrow.left.and.right"))
        for arrow in [sideways, downArrow] {
            arrow.tintColor = .tertiaryLabel
            arrow.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        }
        for subview in [caption, pill, sideways, downArrow] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            area.addSubview(subview)
        }
        weightLabel.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(weightLabel)
        NSLayoutConstraint.activate([
            caption.topAnchor.constraint(equalTo: area.topAnchor, constant: 16),
            caption.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: 12),
            caption.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -12),
            sideways.centerXAnchor.constraint(equalTo: area.centerXAnchor),
            sideways.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: 56),
            pill.topAnchor.constraint(equalTo: sideways.bottomAnchor, constant: 12),
            pill.centerXAnchor.constraint(equalTo: area.centerXAnchor),
            pill.widthAnchor.constraint(greaterThanOrEqualToConstant: 104),
            pill.widthAnchor.constraint(lessThanOrEqualTo: area.widthAnchor, constant: -24),
            pill.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            weightLabel.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 12),
            weightLabel.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -12),
            weightLabel.topAnchor.constraint(equalTo: pill.topAnchor, constant: 6),
            weightLabel.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -6),
            downArrow.centerXAnchor.constraint(equalTo: area.centerXAnchor),
            downArrow.topAnchor.constraint(equalTo: pill.bottomAnchor, constant: 18),
            area.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: 134),
        ])

        let scrubber = SetValueScrubber(host: pill, lifting: pill, allowsHold: true, kind: { [kind] in kind }, value: { [weak self] in
            self?.weight ?? 0
        })
        scrubber.accent = { Theme.sgymAccent }
        scrubber.recordsLessonUsage = false
        scrubber.onChange = { [weak self] value, _ in
            guard let self else { return }
            self.weight = value
            let level = self.scrubber?.activeLevel ?? 0
            if self.step == .light ? level == 0 : level > 0 {
                self.practiced = true
            }
        }
        scrubber.onEnd = { [weak self] in self?.updatePracticeStatus() }
        self.scrubber = scrubber
        showWeight()
        return area
    }

    private func adjustPracticeWeight(up: Bool) -> Bool {
        var scrub = SetValueScrub(kind: kind, value: weight)
        if step == .larger { _ = scrub.setDepth(SetValueScrub.levelSpacing) }
        let adjusted = scrub.stepped(from: weight, up: up)
        guard adjusted != weight else { return false }
        weight = adjusted
        practiced = true
        updatePracticeStatus()
        UIAccessibility.post(notification: .announcement, argument: pill.accessibilityValue)
        return true
    }

    private func advance() {
        if step == .larger {
            dismiss(animated: true)
        } else {
            step = .larger
            practiced = false
            updateStep()
            UIAccessibility.post(notification: .layoutChanged, argument: heading)
        }
    }

    private func updateStep() {
        heading.text = AppLanguage.text(step.title)
        instruction.text = AppLanguage.text(step.instruction)
        downArrow.isHidden = step == .light
        var next = UIButton.Configuration.filled()
        next.title = AppLanguage.text(step == .light ? "Next" : "Done")
        next.buttonSize = .large
        next.cornerStyle = .capsule
        nextButton.configuration = next
        updatePracticeStatus()
    }

    private func updatePracticeStatus() {
        let message = step == .light ? "Weight adjusted" : "Larger step used"
        practiceStatus.text = AppLanguage.text(message)
        practiceStatus.isHidden = !practiced
    }

    private func showWeight() {
        let display = SetValueScrub.display(weight, kind: kind)
        weightLabel.text = "\(display.value) \(display.unit)"
        pill.accessibilityValue = weightLabel.text
    }

    private func style(_ label: UILabel, as textStyle: UIFont.TextStyle, color: UIColor = .label) {
        label.font = .preferredFont(forTextStyle: textStyle)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 0
    }
}
