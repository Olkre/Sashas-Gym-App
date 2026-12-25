import UIKit
import UniformTypeIdentifiers

final class WorkoutImportViewController: UIViewController, UIDocumentPickerDelegate {
    private let store: GymStore
    private let openCoach: (() -> Void)?
    private let stack = UIStackView()
    private let results = UIStackView()
    private let choose = UIButton(type: .system)
    private let zone = UISegmentedControl(items: ["Local time", "UTC"])
    private let review = UIButton(type: .system)
    private let confirm = UIButton(type: .system)
    private let status = UILabel()
    private var source: (name: String, text: String, csv: Bool)?
    private var preview: WorkoutImportPreview?
    private var busy = false { didSet { updateControls() } }

    init(store: GymStore, openCoach: (() -> Void)?) {
        self.store = store
        self.openCoach = openCoach
        super.init(nibName: nil, bundle: nil)
        title = "Import workouts"
        navigationItem.largeTitleDisplayMode = .never
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 14
        results.axis = .vertical
        results.spacing = 12
        view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -20),
        ])
        stack.addArrangedSubview(label("Choose an SGym CSV or JSON export, then review it before saving."))
        configure(choose, "Choose export", action: #selector(chooseFile))
        zone.selectedSegmentIndex = 0
        zone.accessibilityLabel = "Time zone used in the CSV export"
        zone.addTarget(self, action: #selector(changeZone), for: .valueChanged)
        stack.addArrangedSubview(zone)
        configure(review, "Review export", action: #selector(reviewFile))
        status.font = .preferredFont(forTextStyle: .subheadline)
        status.adjustsFontForContentSizeCategory = true
        status.numberOfLines = 0
        stack.addArrangedSubview(status)
        stack.addArrangedSubview(results)
        configure(confirm, "Import workouts", action: #selector(save))
        if openCoach != nil {
            let coach = UIButton(type: .system)
            configure(coach, "Use Coach for screenshots or notes", action: #selector(showCoach))
        }
        updateControls()
    }

    private func configure(_ button: UIButton, _ title: String, action: Selector) {
        var config = UIButton.Configuration.tinted()
        config.title = title
        config.baseForegroundColor = Theme.accent
        button.configuration = config
        button.addTarget(self, action: action, for: .touchUpInside)
        stack.addArrangedSubview(button)
    }

    private func label(_ text: String, style: UIFont.TextStyle = .body) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }

    private var payloads: [String] { preview?.workouts.compactMap(\.payload) ?? [] }

    private func updateControls() {
        choose.isEnabled = !busy
        zone.isHidden = source?.csv != true
        zone.isEnabled = !busy
        review.isEnabled = source != nil && !busy
        confirm.isHidden = preview == nil
        confirm.isEnabled = !payloads.isEmpty && !busy
        confirm.configuration?.title = "Import \(payloads.count) workouts"
    }

    private func displayPreview() {
        results.arrangedSubviews.forEach { $0.removeFromSuperview() }
        defer { updateControls() }
        guard let preview else { return }
        results.addArrangedSubview(label("Weight units: \(preview.unit). Duplicates and workouts with unmatched exercises are skipped.", style: .subheadline))
        for workout in preview.workouts {
            let state = workout.duplicate ? "Possible duplicate" : workout.payload == nil ? "Unmatched exercises" : "Ready"
            let title = label(workout.title, style: .headline)
            title.accessibilityTraits.insert(.header)
            results.addArrangedSubview(title)
            let date = workout.date.formatted(date: .abbreviated, time: .shortened)
            results.addArrangedSubview(label("\(date) · \(workout.setCount) sets · \(state)", style: .subheadline))
            for exercise in workout.exercises {
                results.addArrangedSubview(label(exercise.match ?? "\(exercise.name) · No unique match", style: .footnote))
            }
        }
    }

    @objc private func chooseFile() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.commaSeparatedText, .json], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        preview = nil
        source = nil
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 2_000_000 else { throw ConvexError(message: "Choose an export under 2 MB.") }
            let text = try String(contentsOf: url, encoding: .utf8)
            source = (url.lastPathComponent, text, url.pathExtension.lowercased() == "csv")
            status.text = url.lastPathComponent
        } catch { status.text = error.localizedDescription }
        displayPreview()
    }

    @objc private func changeZone() {
        preview = nil
        status.text = source?.name
        displayPreview()
    }

    @objc private func reviewFile() {
        guard let source, !busy else { return }
        busy = true
        preview = nil
        displayPreview()
        status.text = "Reviewing export…"
        let timeZone = zone.selectedSegmentIndex == 0 ? TimeZone.current.identifier : "UTC"
        Task {
            defer { busy = false }
            do {
                preview = try await store.featureQuery("workoutImport:preview", args: ["text": source.text, "csvTimeZone": timeZone])
                status.text = source.name
                displayPreview()
            } catch { status.text = error.localizedDescription }
        }
    }

    @objc private func save() {
        let payloads = payloads
        guard !busy, !payloads.isEmpty else { return }
        busy = true
        Task {
            var imported = 0
            var skipped = 0
            do {
                for payload in payloads {
                    status.text = "Saving workouts… \(imported + skipped) of \(payloads.count)"
                    let saved: Bool = try await store.featureMutation("workoutImport:save", args: ["payload": payload])
                    if saved { imported += 1 } else { skipped += 1 }
                }
                status.text = "Imported \(imported) workouts. Skipped \(skipped) already saved."
            } catch {
                status.text = "Imported \(imported) before stopping. \(error.localizedDescription)"
            }
            preview = nil
            displayPreview()
            busy = false
        }
    }

    @objc private func showCoach() { if !busy { openCoach?() } }
}
